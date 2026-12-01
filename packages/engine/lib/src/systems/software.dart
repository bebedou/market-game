import '../accounting/ledger.dart';
import '../content/software_def.dart';
import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/rng.dart';
import '../core/safe_int.dart';
import '../state/businesses.dart' show softwareBuyer;
import '../state/entities.dart' show Company;
import '../state/factory.dart' show monthOf;
import '../state/fixed_assets.dart' show monthsWear;
import '../state/labs.dart' show dailyPay;
import '../state/orders.dart';
import '../state/software.dart';
import '../state/software_rules.dart';
import '../state/talent.dart';
import '../state/world_state.dart';
import 'events.dart';
import 'licences.dart';
import 'settlement.dart';
import 'software_tenders.dart';
import 'startups.dart';
import 'stocks.dart' show ownListing;
import 'tick_system.dart';

/// Entity keys within [RngStream.software], one range per kind of draw.
const _rivalKeys = 1000000;
const _foundingKey = 2000000;
const _offerKeys = 3000000;

/// Runs the world market for software and the products of software
/// companies.
///
/// Every day, each product's customers pay their share of a month, and its
/// people, offices, marketing and serving those customers are billed to its
/// company. On the first of the month the market turns: the standard rises,
/// every product's people build it further, first versions close enough to
/// the standard go on sale, rivals start up or fold, and the customers who
/// change products that month, with those new to software, go to products
/// by how far ahead they are, their price, their marketing and what their
/// customers say. Runs before settlement, which pays the bills.
final class SoftwareSystem implements TickSystem {
  const SoftwareSystem();

  @override
  void run(WorldState world, TickContext context) {
    final def = context.content.software;
    final market = world.softwareMarket;
    if (def == null || market == null) return;
    final first = context.day.isFirstOfMonth;
    if (first || !world.keyPeople.any((person) => person.forSoftware)) {
      _people(world, context, def, monthly: first);
    }
    if (first) _month(world, context, def, market);
    SoftwareTenders.day(world, context, def, market);
    _bill(world, context, def, market);
  }

  /// The market for software people: candidates there too long are taken,
  /// new ones come until it is full, builders and sales people apart, and
  /// those at work count a month.
  void _people(
    WorldState world,
    TickContext context,
    SoftwareDef def, {
    required bool monthly,
  }) {
    var waiting = 0;
    var selling = 0;
    for (final person in world.keyPeople) {
      if (!person.forSoftware) continue;
      switch (person.status) {
        case KeyStatus.candidate:
          if (context.day.number - person.since.number >= def.candidateDays) {
            person.status = KeyStatus.gone;
          } else if (person.role == KeyRole.sales) {
            selling++;
          } else {
            waiting++;
          }
        case KeyStatus.employed:
          if (person.rival case final rival?) {
            // A start-up's ending moves its people on itself.
            if (monthly) person.monthsWorked++;
            assert(
              world.softwareMarket!.rivals[rival.index].venture?.end == null,
              'Someone works for a start-up that ended',
            );
            continue;
          }
          final software = world.software[person.software!.index];
          if (!software.running ||
              !world.companies[software.company.index].isActive) {
            person
              ..status = KeyStatus.gone
              ..software = null;
          } else if (monthly) {
            person.monthsWorked++;
          }
        case KeyStatus.gone:
      }
    }
    for (; waiting < def.candidates; waiting++) {
      final id = KeyPersonId(world.keyPeople.length);
      world.keyPeople.add(
        newCandidate(
          def,
          id,
          context.day,
          context.rng(RngStream.software, id.index),
          forSoftware: true,
        ),
      );
    }
    for (; selling < def.salesCandidates; selling++) {
      final id = KeyPersonId(world.keyPeople.length);
      world.keyPeople.add(
        newCandidate(
          def,
          id,
          context.day,
          context.rng(RngStream.software, id.index),
          forSoftware: true,
          roles: const [KeyRole.sales],
        ),
      );
    }
  }

  void _month(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareMarket market,
  ) {
    final day = context.day;
    final ledger = context.ledger;
    for (final (i, field) in market.fields.indexed) {
      field.standard += fieldRise(def, i);
    }
    // The players' products.
    for (final software in world.software) {
      if (!software.running) continue;
      final company = world.companies[software.company.index];
      if (!company.isActive) {
        closeSoftware(
          world,
          market,
          software,
          SoftwareStatus.closed,
          ledger: ledger,
        );
        continue;
      }
      _amortise(def, ledger, company, software);
      _build(world, context, def, market, software);
      if (software.offer case final offer? when offer.expires < day) {
        software.offer = null;
      }
    }
    // The rivals.
    for (final rival in market.rivals) {
      if (rival.status == RivalStatus.folded) continue;
      final field = market.fields[rival.field];
      final rng = context.rng(RngStream.software, _rivalKeys + rival.id.index);
      if (rival.venture != null) {
        // A start-up builds as fast as its people do.
        Startups.pace(world, def, rival);
      } else if (!rival.rest) {
        // Its share of its field a month ago against the month before.
        final lost =
            partsOf(rival.customers, field.customers) <
            partsOf(rival.customersBefore, field.customersBefore);
        if (rival.selling && lost) {
          // Losing customers, it puts more into its product, up to what
          // would hold it level with the best.
          final leader = _leaderEdge(world, market, rival.field);
          // What holds level with the leader on an IP halfway through its
          // life: a young IP can pull ahead, an old one falls back.
          final most =
              steadyPace(def, rival.field, leader) * midLife(def, rival.field);
          final raised = rival.basePace + def.response;
          rival.basePace = raised < most
              ? raised
              : most > rival.basePace
              ? most
              : rival.basePace;
        }
        final swing =
            (def.paceSpread * rival.basePace) *
            (rng.nextFx().timesInt(2) - Fx.one);
        rival.pace =
            rival.basePace +
            (rival.pace - rival.basePace) * const Fx.raw(8000) +
            swing;
        if (rival.pace.isNegative) rival.pace = Fx.zero;
      }
      final lead = rival.level - field.standard;
      final ahead = lead > Fx.zero ? lead : Fx.zero;
      // Everyone else, as one, never ages: its products come and go. A
      // start-up's IP ages from its launch, as a player's does.
      final age = rival.rest || (rival.venture != null && !rival.selling)
          ? Fx.one
          : ageFactor(def, rival.field, day.number - rival.ipSince.number);
      rival.level += rival.pace.div((Fx.one + def.hardness * ahead) * age);
      if (rival.status == RivalStatus.building &&
          rival.level >= field.standard - def.launchGap) {
        rival
          ..status = RivalStatus.selling
          ..launchedOn = day;
        if (rival.venture != null) {
          rival
            ..ipSince = day
            ..renewsOn = renewalDay(def, rival.field, day, rng.nextFx());
        }
        context.events.add(RivalLaunched(rival: rival.id));
      }
      if (rival.renewsOn case final due? when rival.selling && !(due > day)) {
        // Its next generation goes on sale, ahead of the last, and ages
        // from new.
        rival
          ..level += def.renewalStep
          ..ipSince = day
          ..generation += 1
          ..renewsOn = renewalDay(def, rival.field, day, rng.nextFx());
        context.events.add(
          RivalRenewed(rival: rival.id, generation: rival.generation),
        );
      }
      if (rival.startup &&
          rival.venture == null &&
          monthOf(day) - monthOf(rival.founded) >= def.foldMonths &&
          rival.customers < def.foldCustomers) {
        rival.status = RivalStatus.folded;
        market.restOf(rival.field).customers += rival.customers;
        rival.customers = 0;
        if (rival.launchedOn != null) {
          context.events.add(RivalFolded(rival: rival.id));
        }
      }
    }
    _found(world, context, def, market);
    for (var field = 0; field < market.fields.length; field++) {
      // Companies buy business software by tender, not by the month's turn.
      if (def.fields[field].business) continue;
      _turn(world, context, def, market, field);
    }
    SoftwareTenders.month(world, context, def, market);
    if (def.ventures case final ventures?) {
      Startups.month(world, context, def, ventures, market);
    }
    if (def.licensing case final licensing?) {
      Licences.month(world, context, def, licensing, market);
    }
    for (final software in world.software) {
      if (!software.running) continue;
      software.record(
        SoftwareMonth(
          day: day,
          customers: software.customers,
          revenue: softwareRevenue(world, def, software),
          lead: software.level - market.fields[software.field].standard,
          bestRival: bestRivalLead(market, software.field),
          profit: softwareMonthProfit(world, context.content, def, software),
        ),
      );
      final stage = earnedStage(
        world,
        def,
        software,
        listed: ownListing(world.stocks, software.company) != null,
      );
      if (stage != software.stage) {
        software
          ..stage = stage
          ..stageSince = day;
        context.events.add(
          SoftwareStageReached(
            software: software.id,
            company: software.company,
            stage: stage.index,
          ),
        );
      }
      _offer(world, context, def, market, software);
    }
  }

  /// A month's amortisation of [software]'s IP in use.
  void _amortise(
    SoftwareDef def,
    Ledger ledger,
    Company company,
    Software software,
  ) {
    var worn = Money.zero;
    for (final ip in software.ips) {
      if (ip.status != IpStatus.inUse) continue;
      final wear = monthsWear(ip.book, def.ipLifeYears);
      ip.book -= wear;
      worn += wear;
    }
    if (worn <= Money.zero) return;
    ledger.post(
      company,
      debit: AccountKind.amortisation,
      credit: AccountKind.intangibles,
      amount: worn,
      reason: EntryReason.amortisation,
    );
  }

  /// A month of [software]'s team's work: the IP in use, and any next
  /// generation, each by its share of the work, slower the further ahead
  /// and the older it is. A first version close enough to the standard goes
  /// on sale; a next generation that passes the one in use replaces it.
  void _build(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareMarket market,
    Software software,
  ) {
    final day = context.day;
    final field = market.fields[software.field];
    final power = softwareBuildPower(world, def, software.id);
    final current = software.current;
    final next = software.next;
    final share = next == null ? Fx.zero : software.effort;
    void work(SoftwareIp ip, Fx power) {
      ip.level += softwareProgress(
        def,
        power,
        ip.level - field.standard,
        age: ageFactor(def, software.field, ipAge(ip, day)),
      );
    }

    work(current, power * (Fx.one - share));
    if (next != null) work(next, power * share);
    if (software.status == SoftwareStatus.building &&
        software.level >= field.standard - def.launchGap) {
      software
        ..status = SoftwareStatus.selling
        ..launchedOn = day;
      current
        ..status = IpStatus.inUse
        ..launchedOn = day;
      context.events.add(
        SoftwareLaunched(software: software.id, company: software.company),
      );
    }
    if (next != null && next.level >= current.level) {
      retireIp(
        context.ledger,
        world.companies[software.company.index],
        current,
        AccountKind.writeOffs,
      );
      next
        ..status = IpStatus.inUse
        ..launchedOn = day;
      software.effort = Fx.zero;
      context.events.add(
        SoftwareGenerationLaunched(
          software: software.id,
          company: software.company,
          generation: next.generation,
        ),
      );
    }
  }

  /// The furthest any product selling in [field] stands ahead.
  Fx _leaderEdge(WorldState world, SoftwareMarket market, int field) {
    final standard = market.fields[field].standard;
    var best = Fx.zero;
    for (final rival in market.rivals) {
      if (!rival.selling || rival.field != field) continue;
      final edge = rival.level - standard;
      if (edge > best) best = edge;
    }
    for (final software in world.software) {
      if (software.status != SoftwareStatus.selling ||
          software.field != field) {
        continue;
      }
      final edge = software.level - standard;
      if (edge > best) best = edge;
    }
    return best;
  }

  /// Now and then a rival starts up in a field, its team drawn as anyone's
  /// is.
  void _found(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareMarket market,
  ) {
    final rng = context.rng(RngStream.software, _foundingKey);
    if (rng.nextFx() >= def.foundingChance) return;
    if (def.ventures case final ventures?) {
      Startups.found(world, context, def, ventures, market, rng);
      return;
    }
    final engineers = <Fx>[];
    final designers = <Fx>[];
    for (var i = 0; i < def.startupTeam; i++) {
      final power = def.levels[drawLevel(def, rng)].power;
      (rng.nextInt(2) == 0 ? engineers : designers).add(power);
    }
    final taken = {for (final rival in market.rivals) rival.name};
    var name = def.startupNames[rng.nextInt(def.startupNames.length)];
    for (var n = 2; taken.contains(name); n++) {
      name = '${def.startupNames[rng.nextInt(def.startupNames.length)]} $n';
    }
    // Start-ups sell to consumers: fields sold to businesses come last.
    final field = rng.nextInt(
      def.fields.where((field) => !field.business).length,
    );
    final pace = teamPower(engineers, def.decay) * def.progress;
    market.rivals.add(
      SoftwareRival(
        id: SoftwareRivalId(market.rivals.length),
        name: name,
        founded: context.day,
        status: RivalStatus.building,
        level: market.fields[field].standard - def.startGap,
        customers: 0,
        price: def.startupPrice,
        marketingShare: const Fx.raw(1000),
        marketingBudget: def.startupMarketing,
        pace: pace,
        basePace: pace,
        appeal: softwareAppeal(def, teamPower(designers, def.decay)),
        field: field,
        startup: true,
        renewsOn: renewalDay(def, field, context.day, rng.nextFx()),
      ),
    );
  }

  /// The month's customers in [field]: some of every product's leave, the
  /// field grows or shrinks with the economy, and those choosing go where
  /// they are drawn.
  void _turn(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareMarket market,
    int field,
  ) {
    final state = market.fields[field];
    final reference = softwareReferencePrice(world, def, field);
    state.customersBefore = state.customers;
    for (final rival in market.rivals) {
      if (rival.field == field) rival.customersBefore = rival.customers;
    }
    final demand = softwareDemand(world, context.content);
    final yearly =
        softwareTrend(def, field, state.customers) -
        def.cycle * (Fx.one - demand);
    final growth = mulDivRound(state.customers, yearly.raw, Fx.scale * 12);
    final products = softwareProducts(world, def, field, reference);
    final selling = [for (final product in products) product.selling];
    final leaving = List.filled(products.length, 0);
    final draws = [
      for (final product in products)
        softwareDraw(def, field, product.edge, product.price, reference),
    ];
    var pool = growth;
    for (final (i, product) in products.indexed) {
      if (!selling[i]) continue;
      final churn = softwareChurn(
        def,
        field,
        product.edge,
        product.price,
        reference,
      );
      leaving[i] = mulDivRound(product.customers, churn.raw, Fx.scale);
      pool += leaving[i];
    }
    if (pool < 0) pool = 0;
    // Marketing wins those it reaches as its product compares with what the
    // field's customers use, whatever the field's size; what customers say
    // shares out the rest.
    final usual = softwareUsualOf(def, field, products, reference);
    final won = [
      for (final (i, product) in products.indexed)
        selling[i]
            ? softwareWon(
                def,
                softwareReach(def, field, product.marketing),
                draws[i],
                usual,
              )
            : 0,
    ];
    final wanted = won.fold<int>(0, (sum, count) => sum + count);
    final byMarketing = wanted > pool ? shareOut(pool, won) : won;
    final told = pool - byMarketing.fold<int>(0, (sum, count) => sum + count);
    final byWord = shareOut(told, [
      for (final (i, product) in products.indexed)
        selling[i] ? mulDivRound(product.customers, draws[i].raw, Fx.scale) : 0,
    ]);
    final gains = [
      for (var i = 0; i < products.length; i++) byMarketing[i] + byWord[i],
    ];
    final placed = gains.fold(0, (sum, gain) => sum + gain);
    final rest = market.restOf(field);
    // What rounding leaves, and a shrinking field's losses beyond its
    // leavers, fall to everyone else.
    gains[rest.id.index] += pool - placed;
    final rivals = market.rivals.length;
    for (var i = 0; i < products.length; i++) {
      if (!selling[i] && gains[i] == 0) continue;
      final after = products[i].customers - leaving[i] + gains[i];
      if (i < rivals) {
        market.rivals[i].customers = after;
      } else {
        world.software[i - rivals].customers = after;
      }
    }
    state.customers = 0;
    for (final rival in market.rivals) {
      if (rival.field != field) continue;
      if (rival.customers < 0) {
        // Only everyone else can run short, in a field shrinking fast.
        rival.customers = 0;
      }
      state.customers += rival.customers;
    }
    for (final software in world.software) {
      if (software.field == field) state.customers += software.customers;
    }
  }

  /// Now and then the biggest rival in its field offers to buy a software
  /// company that sells enough, for what it is worth and a premium.
  void _offer(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareMarket market,
    Software software,
  ) {
    if (software.status != SoftwareStatus.selling || software.offer != null) {
      return;
    }
    if (softwareRevenue(world, def, software) < def.offerRevenue) return;
    final rng = context.rng(RngStream.software, _offerKeys + software.id.index);
    if (rng.nextFx() >= def.offerChance) return;
    final buyer = softwareBuyer(world, software.field);
    if (buyer == null) return;
    // A company holding nothing else is bought whole, cash and all; beside
    // other businesses, the software alone.
    final value = softwareWorth(world, context.content, def, software);
    final worth = holdsSoftwareAlone(world, software.company)
        ? value.worth
        : value.business;
    final premium =
        def.minPremium + (def.maxPremium - def.minPremium) * rng.nextFx();
    final price = worth.times(premium);
    if (price <= Money.zero) return;
    software.offer = SoftwareOffer(
      rival: buyer.id,
      price: price,
      expires: context.day + def.offerDays,
    );
    context.events.add(
      SoftwareOfferMade(
        software: software.id,
        company: software.company,
        rival: buyer.id,
        price: price,
      ),
    );
  }

  /// A day of every running product: its customers pay, and its costs are
  /// billed. What its team costs building IP goes onto its company's books.
  void _bill(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareMarket market,
  ) {
    final day = context.day;
    final days = daysInMonth(day.date.year, day.date.month);
    for (final software in world.software) {
      if (!software.running) continue;
      final company = world.companies[software.company.index];
      if (!company.isActive) continue;
      final revenue = Money(
        mulDivRound(softwareRevenue(world, def, software).cents, 1, days),
      );
      if (revenue > Money.zero) {
        context.ledger.pay(
          payer: world.elsewhere,
          payerAccount: AccountKind.spending,
          payee: company,
          payeeAccount: AccountKind.revenue,
          amount: revenue,
          reason: EntryReason.subscription,
        );
      }
      void charge(
        AccountKind account,
        EntryReason reason,
        Money amount, {
        bool services = true,
      }) {
        if (amount <= Money.zero) return;
        bill(
          context.ledger,
          company,
          account,
          Payable(
            creditor: services
                ? world.services.partyRef
                : world.elsewhere.partyRef,
            creditorAccount: AccountKind.revenue,
            reason: reason,
            amount: amount,
            due: day,
          ),
        );
      }

      charge(
        AccountKind.spending,
        EntryReason.serving,
        revenue.times(softwareServing(def, software)),
      );
      // Marketing starts with the first version: before, there is nothing
      // to sell. Companies buy by tender: no marketing.
      if (software.status == SoftwareStatus.selling &&
          !sellsToBusinesses(def, software)) {
        charge(
          AccountKind.marketing,
          EntryReason.marketing,
          Money(mulDivRound(software.marketing.cents, 1, days)),
        );
      }
      charge(
        AccountKind.spending,
        EntryReason.office,
        Money(mulDivRound(softwareOffice(world, def, software).cents, 1, days)),
      );
      final level = softwareWageLevel(world, context.content, software.country);
      var pay = Money.zero;
      for (final person in softwarePeople(world, software.id)) {
        final daily = dailyPay(softwareSalary(def, person, level));
        pay += daily;
        charge(
          AccountKind.salaries,
          EntryReason.salary,
          daily,
          services: false,
        );
      }
      final share = buildingShare(software);
      final building = software.next ?? software.current;
      final capitalised = pay.times(share);
      if (capitalised > Money.zero && building.status == IpStatus.building) {
        building.book += capitalised;
        context.ledger.post(
          company,
          debit: AccountKind.intangibles,
          credit: AccountKind.capitalised,
          amount: capitalised,
          reason: EntryReason.ipDevelopment,
        );
      }
    }
  }
}

/// Retires [ip] of [company]'s: what is left of it in the books goes to
/// [to], written off ([AccountKind.writeOffs]) or set against a sale
/// ([AccountKind.disposals]).
void retireIp(Ledger ledger, Company company, SoftwareIp ip, AccountKind to) {
  if (ip.book > Money.zero) {
    ledger.post(
      company,
      debit: to,
      credit: AccountKind.intangibles,
      amount: ip.book,
      reason: to == AccountKind.disposals
          ? EntryReason.softwareSale
          : EntryReason.closure,
    );
  }
  ip
    ..book = Money.zero
    ..status = IpStatus.retired;
}

/// Ends [software] with [status]: its people leave, its customers go to
/// [to], or to everyone else in its field, and its IP leaves its company's
/// books, sold with it or written off.
void closeSoftware(
  WorldState world,
  SoftwareMarket market,
  Software software,
  SoftwareStatus status, {
  required Ledger ledger,
  SoftwareRival? to,
}) {
  for (final person in softwarePeople(world, software.id)) {
    person
      ..status = KeyStatus.gone
      ..software = null;
  }
  final company = world.companies[software.company.index];
  // Its contracts end, and its bids stand no more.
  for (final contract in market.contracts) {
    if (contract.software == software.id) contract.ended = true;
  }
  for (final tender in market.tenders) {
    if (tender.isOpen && tender.bidSoftware == software.id) {
      tender
        ..bidSoftware = null
        ..bidPrice = null;
    }
  }
  for (final ip in software.ips) {
    if (ip.status == IpStatus.retired) continue;
    retireIp(
      ledger,
      company,
      ip,
      status == SoftwareStatus.sold
          ? AccountKind.disposals
          : AccountKind.writeOffs,
    );
  }
  // A business product's customers, its contracts' seats, go too, though
  // a business field counts no customers.
  (to ?? market.restOf(software.field)).customers += software.customers;
  software
    ..customers = 0
    ..offer = null
    ..status = status;
}
