import '../accounting/ledger.dart';
import '../content/content_db.dart';
import '../content/software_def.dart';
import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/rng.dart';
import '../core/safe_int.dart';
import '../state/entities.dart';
import '../state/licences.dart';
import '../state/software.dart';
import '../state/software_rules.dart';
import '../state/startup_rules.dart';
import '../state/startups.dart';
import '../state/stocks.dart' show holdingOwner;
import '../state/talent.dart';
import '../state/taxation.dart' show taxGain;
import '../state/world_state.dart';
import 'events.dart';
import 'tick_system.dart';

/// Entity keys within [RngStream.software] for start-ups' draws, apart
/// from the software system's.
const _exitKeys = 4000000;

/// Start-ups with teams, cash and owners (see [SoftwareVenturesDef]): each
/// is a rival run by formula whose pace is what its named people build,
/// whose cash pays for them, and which raises rounds by its stage, open to
/// the player for a while. Out of cash with no one to fund it, it folds and
/// its people go back on the market; selling past its field's leader, that
/// leader buys it.
abstract final class Startups {
  /// A start-up founded today in any field and any country, its team of
  /// [SoftwareVenturesDef.teamMin] to [SoftwareDef.startupTeam] drawn as
  /// anyone's is, an engineer first, and its founders' cash enough for
  /// [SoftwareVenturesDef.foundersMonths] of its costs.
  static void found(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareVenturesDef ventures,
    SoftwareMarket market,
    Rng rng,
  ) {
    final content = context.content;
    final day = context.day;
    final field = rng.nextInt(def.fields.length);
    final country = CountryId(rng.nextInt(content.countries.length));
    final size =
        ventures.teamMin + rng.nextInt(def.startupTeam - ventures.teamMin + 1);
    final taken = {for (final rival in market.rivals) rival.name};
    var name = def.startupNames[rng.nextInt(def.startupNames.length)];
    for (var n = 2; taken.contains(name); n++) {
      name = '${def.startupNames[rng.nextInt(def.startupNames.length)]} $n';
    }
    final id = SoftwareRivalId(market.rivals.length);
    final people = <KeyPerson>[];
    for (var i = 0; i < size; i++) {
      final person = KeyPersonId(world.keyPeople.length);
      final drawn = newCandidate(
        def,
        person,
        day,
        context.rng(RngStream.software, person.index),
        forSoftware: true,
        roles: i == 0 ? const [KeyRole.engineer] : buildingRoles,
      );
      drawn
        ..status = KeyStatus.employed
        ..rival = id;
      world.keyPeople.add(drawn);
      people.add(drawn);
    }
    final costs =
        peoplePayroll(world, content, def, country, people) +
        peopleOffice(world, def, country, people.length);
    final rival = SoftwareRival(
      id: id,
      name: name,
      founded: day,
      status: RivalStatus.building,
      level: market.fields[field].standard - def.startGap,
      customers: 0,
      price: def.startupPrice,
      marketingShare: const Fx.raw(1000),
      marketingBudget: Money.zero,
      pace: Fx.zero,
      basePace: Fx.zero,
      appeal: Fx.zero,
      field: field,
      startup: true,
      renewsOn: renewalDay(def, field, day, rng.nextFx()),
      venture: Venture(
        country: country,
        cash: costs.timesInt(ventures.foundersMonths),
        founded: day,
      ),
    );
    pace(world, def, rival);
    market.rivals.add(rival);
  }

  /// Sets start-up [rival]'s pace and appeal from what its people build and
  /// design, at their true levels.
  static void pace(WorldState world, SoftwareDef def, SoftwareRival rival) {
    final people = venturePeople(world, rival.id);
    rival
      ..pace = peopleBuildPower(def, people) * def.progress
      ..basePace = rival.pace
      ..appeal = softwareAppeal(def, peopleDesignPower(def, people));
  }

  /// A month of every start-up still running, once the market has turned:
  /// it bills and pays, records the month, earns its stage, closes a round
  /// due, is bought, folds, opens a round, hires, and sets next month's
  /// marketing.
  static void month(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareVenturesDef ventures,
    SoftwareMarket market,
  ) {
    final content = context.content;
    final day = context.day;
    for (final rival in [...market.rivals]) {
      final venture = rival.venture;
      if (venture == null || !ventureOpen(rival)) continue;
      final people = venturePeople(world, rival.id);
      final revenue = rivalMonthRevenue(world, def, rival);
      final costs = ventureCosts(world, content, def, rival);
      venture.cash += revenue - costs;
      if (rival.status == RivalStatus.building) {
        venture.ipBook += peoplePayroll(
          world,
          content,
          def,
          venture.country,
          people,
        );
      } else if (venture.ipBook > Money.zero) {
        // Written down at twice the straight-line rate of an IP's life.
        venture.ipBook -= Money(
          mulDivRound(venture.ipBook.cents, 2, def.ipLifeYears * 12),
        );
      }
      final customers = ventureCustomers(world, def, rival);
      venture.record(
        SoftwareMonth(
          day: day,
          customers: customers,
          revenue: revenue,
          lead: rival.level - market.fields[rival.field].standard,
          bestRival: bestRivalLead(market, rival.field),
          profit: revenue - costs,
        ),
      );
      final stage = stageEarned(
        world,
        def,
        stage: venture.stage,
        selling: rival.selling,
        monthRevenue: revenue,
        history: venture.history,
        growth: historyGrowth(venture.history, customers),
      );
      if (stage != venture.stage) {
        venture
          ..stage = stage
          ..stageSince = day;
      }
      if (venture.round case final round? when !(round.closes > day)) {
        closeRound(context, rival, venture, round);
      }
      if (_sold(world, context, def, ventures, market, rival, revenue)) {
        continue;
      }
      if (venture.round == null) {
        _raise(world, context, def, ventures, rival, costs - revenue);
      }
      // Out of cash with no round to come, it folds.
      if (venture.cash.isNegative && venture.round == null) {
        end(
          world,
          context.content,
          context.ledger,
          market,
          rival,
          VentureEnd.folded,
          day: day,
          events: context.events,
        );
        continue;
      }
      _hire(world, context, def, ventures, rival, costs - revenue);
      venture.marketing =
          rival.selling &&
              !def.fields[rival.field].business &&
              venture.cash > Money.zero
          ? venture.cash.times(ventures.marketingShare)
          : Money.zero;
      rival.marketingBudget = venture.marketing;
    }
  }

  /// Opens [rival]'s next round once its cash covers fewer than
  /// [SoftwareVenturesDef.roundBelowMonths] of its [loss] a month, if its
  /// stage allows one, the last was long enough ago and investors would
  /// value it at all: [SoftwareVenturesDef.roundRunway] months of its loss,
  /// for the share that buys at its valuation, at most what its stage
  /// allows.
  static void _raise(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareVenturesDef ventures,
    SoftwareRival rival,
    Money loss,
  ) {
    final venture = rival.venture!;
    if (loss <= Money.zero) return;
    if (venture.cash >= loss.timesInt(ventures.roundBelowMonths)) return;
    final next = roundAfter(def, venture.stage, venture.rounds);
    if (next == null) return;
    if (venture.rounds.lastOrNull case final last?
        when monthsBetween(last.day, context.day) < def.roundMonths) {
      return;
    }
    final worth = ventureWorth(world, context.content, def, rival).worth;
    if (worth <= Money.zero) return;
    // It raises what it needs for a while, selling the share that buys at
    // its valuation, at most what its stage allows.
    var share = next.share;
    var money = roundMoney(worth, share);
    if (ventures.roundRunway > 0) {
      final need = loss.timesInt(ventures.roundRunway);
      if (need < money) {
        money = need;
        share = Fx.raw(mulDivRound(need.cents, Fx.scale, (worth + need).cents));
      }
    }
    if (money <= Money.zero || share <= Fx.zero) return;
    venture.round = VentureRound(
      series: next.series,
      share: share,
      value: worth,
      money: money,
      opens: context.day,
      closes: context.day + ventures.roundDays,
    );
    context.events.add(
      StartupRoundOpened(
        rival: rival.id,
        series: next.series,
        money: money,
        value: worth,
      ),
    );
  }

  /// Closes [round]: everyone who held [rival] before is diluted by its
  /// share, the player's money in it buys its part of that share, and
  /// other investors take the rest, their money coming in now.
  static void closeRound(
    TickContext context,
    SoftwareRival rival,
    Venture venture,
    VentureRound round,
  ) {
    final keep = Fx.one - round.share;
    for (final stake in venture.stakes) {
      if (stake.held) stake.share = stake.share * keep;
    }
    venture.investors = Fx.one - (Fx.one - venture.investors) * keep;
    final byOwner = <int, Money>{};
    for (final (:owner, :money) in round.pledged) {
      byOwner[owner] = (byOwner[owner] ?? Money.zero) + money;
    }
    for (final MapEntry(key: owner, value: money) in byOwner.entries) {
      final share = Fx.raw(
        mulDivRound(round.share.raw, money.cents, round.money.cents),
      );
      final stake = venture.stakeOf(owner);
      if (stake == null) {
        venture.stakes.add(
          VentureStake(owner: owner, share: share, cost: money),
        );
      } else {
        stake
          ..share += share
          ..cost += money;
      }
    }
    venture
      ..cash += round.left
      ..rounds.add(
        FundingRound(
          day: context.day,
          money: round.money,
          share: round.share,
          value: round.value,
          series: round.series,
        ),
      )
      ..round = null;
    context.events.add(
      StartupRoundClosed(rival: rival.id, series: round.series),
    );
  }

  /// Whether [rival]'s field's leading named rival buys it this month, at
  /// its worth and a premium: once it bills
  /// [SoftwareVenturesDef.exitRevenue] a year, by
  /// [SoftwareVenturesDef.exitChance], unless a round is open or the
  /// player holds more than half of it.
  static bool _sold(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareVenturesDef ventures,
    SoftwareMarket market,
    SoftwareRival rival,
    Money revenue,
  ) {
    final venture = rival.venture!;
    if (!rival.selling || venture.round != null) return false;
    if (venture.playerShare.timesInt(2) > Fx.one) return false;
    final leader = fieldLeader(market, rival.field);
    if (leader == null) return false;
    if (revenue.timesInt(12) <
        ventures.exitRevenue.times(world.macro.priceIndex)) {
      return false;
    }
    final rng = context.rng(RngStream.software, _exitKeys + rival.id.index);
    if (rng.nextFx() >= ventures.exitChance) return false;
    final premium =
        def.minPremium + (def.maxPremium - def.minPremium) * rng.nextFx();
    var price = ventureWorth(
      world,
      context.content,
      def,
      rival,
    ).worth.times(premium);
    if (ventures.exitMultiple case final most?) {
      final cap = revenue.timesInt(12).times(most);
      if (price > cap) price = cap;
    }
    if (price <= Money.zero) return false;
    end(
      world,
      context.content,
      context.ledger,
      market,
      rival,
      VentureEnd.sold,
      day: context.day,
      events: context.events,
      buyer: leader,
      price: price,
    );
    return true;
  }

  /// Hires the best-reputed builder who has waited half their time on the
  /// market, once [rival]'s cash covers [SoftwareVenturesDef.hireMonths] of
  /// its [loss] a month with them on top, and its team isn't full: one a
  /// month, leaving the newest candidates to the player.
  static void _hire(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareVenturesDef ventures,
    SoftwareRival rival,
    Money loss,
  ) {
    final venture = rival.venture!;
    if (venture.cash <= Money.zero) return;
    final team = venturePeople(world, rival.id).length;
    if (team >= def.maxPeople) return;
    final level = softwareWageLevel(world, context.content, venture.country);
    final office = peopleOffice(world, def, venture.country, 1);
    KeyPerson? best;
    for (final person in world.keyPeople) {
      if (person.status != KeyStatus.candidate ||
          !person.forSoftware ||
          person.role == KeyRole.sales ||
          context.day.number - person.since.number < def.candidateDays ~/ 2) {
        continue;
      }
      if (best == null || person.repute > best.repute) best = person;
    }
    if (best == null) return;
    final more = loss + softwareSalary(def, best, level) + office;
    if (more > Money.zero &&
        venture.cash < more.timesInt(ventures.hireMonths)) {
      return;
    }
    best
      ..status = KeyStatus.employed
      ..rival = rival.id
      ..since = context.day
      ..monthsWorked = 0;
  }

  /// Ends start-up [rival] with [how]: folded, its people go back on the
  /// market, its customers to everyone else in its field and the player's
  /// stakes are written off; sold to [buyer] for [price], its people and
  /// customers go to the buyer and the player's stakes are paid their
  /// share, taxed as a gain; bought by the player, the caller moves its
  /// people and customers first. Its contracts end with it.
  static void end(
    WorldState world,
    ContentDb content,
    Ledger ledger,
    SoftwareMarket market,
    SoftwareRival rival,
    VentureEnd how, {
    required Day day,
    List<TickEvent>? events,
    SoftwareRival? buyer,
    Money? price,
  }) {
    final venture = rival.venture!;
    for (final person in venturePeople(world, rival.id)) {
      person.rival = null;
      if (how == VentureEnd.folded) {
        person
          ..status = KeyStatus.candidate
          ..since = day
          ..monthsWorked = 0;
      } else {
        person.status = KeyStatus.gone;
      }
    }
    for (final contract in market.contracts) {
      if (contract.rival == rival.id) contract.ended = true;
    }
    for (final licence in market.licences) {
      if (licence.rival == rival.id &&
          (licence.running || licence.status == LicenceStatus.offered)) {
        licence.status = licence.running
            ? LicenceStatus.ended
            : LicenceStatus.lapsed;
      }
    }
    (buyer ?? market.restOf(rival.field)).customers += rival.customers;
    rival
      ..customers = 0
      ..status = RivalStatus.folded;
    var proceeds = Money.zero;
    final held = venture.stakes.any((stake) => stake.held);
    if (how != VentureEnd.bought) {
      for (final stake in venture.stakes) {
        if (!stake.held) continue;
        final paid = price == null ? Money.zero : price.times(stake.share);
        settleStake(world, content, ledger, stake, paid);
        proceeds += paid;
      }
    }
    venture
      ..round = null
      ..end = how
      ..ended = day
      ..buyer = buyer?.id
      ..price = price;
    switch (how) {
      case VentureEnd.folded:
        events?.add(StartupFolded(rival: rival.id, held: held));
      case VentureEnd.sold:
        events?.add(
          StartupSold(
            rival: rival.id,
            buyer: buyer!.id,
            price: price!,
            proceeds: proceeds,
          ),
        );
      case VentureEnd.bought:
    }
  }

  /// Settles [stake] for [proceeds]: its holder is paid them and its cost
  /// leaves their books, the holding taxed on the gain as on shares sold,
  /// a company's gain or loss its income; nothing paid, it is written off.
  static void settleStake(
    WorldState world,
    ContentDb content,
    Ledger ledger,
    VentureStake stake,
    Money proceeds,
  ) {
    final LedgerParty holder = stake.owner == holdingOwner
        ? world.persons[world.player.index]
        : world.companies[stake.owner];
    if (proceeds > Money.zero) {
      ledger.pay(
        payer: world.elsewhere,
        payerAccount: AccountKind.investments,
        payee: holder,
        payeeAccount: AccountKind.disposals,
        amount: proceeds,
        reason: EntryReason.ventureSale,
      );
    }
    if (stake.cost > Money.zero) {
      ledger.post(
        holder,
        debit: proceeds > Money.zero
            ? AccountKind.disposals
            : AccountKind.writeOffs,
        credit: AccountKind.investments,
        amount: stake.cost,
        reason: EntryReason.ventureSale,
      );
    }
    stake.proceeds = proceeds;
    if (holder is! Person) return;
    var gain = proceeds - stake.cost;
    final market = world.stocks;
    if (market == null) {
      if (gain > Money.zero) taxGain(world, content, ledger, holder, gain);
      return;
    }
    if (gain.isNegative) {
      market.gainsLoss -= gain;
      return;
    }
    final setOff = gain < market.gainsLoss ? gain : market.gainsLoss;
    market.gainsLoss -= setOff;
    gain -= setOff;
    taxGain(world, content, ledger, holder, gain);
  }
}
