import '../content/content_db.dart';
import '../content/software_def.dart';
import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/safe_int.dart';
import '../state/factory.dart' show firstOfMonth, monthOf;
import '../state/software.dart';
import '../state/software_rules.dart';
import '../state/software_tenders.dart';
import '../state/talent.dart';
import '../state/world_state.dart';
import 'observation.dart' show KeyPersonView, candidateViews;
import 'startup_view.dart';

/// A rival in the software market, as anyone sees it.
typedef RivalView = ({
  SoftwareRivalId id,
  String name,
  RivalStatus status,
  int customers,

  /// Its place in `SoftwareDef.fields`.
  int field,

  /// Its share of every customer in its field.
  Fx share,

  /// How far it stands over its field's standard.
  Fx lead,

  /// What its customers pay a month.
  Money price,
  Day founded,
  Day? launchedOn,

  /// Whether it started up during the game.
  bool startup,

  /// Whether it stands for everyone else in its field.
  bool rest,

  /// Which generation of its IP it sells, and the days since that one was
  /// started; zero for everyone else, whose IP doesn't age.
  int generation,
  int ipDays,
});

/// A company's tender for business software, as anyone sees it, with the
/// owner's bid if they made one.
typedef SoftwareTenderView = ({
  int number,
  int field,
  SoftwareBuyer buyer,
  int seats,
  int months,

  /// The least lead over the field's standard it asks.
  Fx floor,

  /// The field's price a seat a month when it opened, and what a vendor's
  /// contracts must come to a year to bid.
  Money reference,
  Money references,
  Day opens,
  Day closes,
  bool renewal,
  SoftwareTenderStatus status,
  SoftwareId? bidSoftware,
  Money? bidPrice,
  String? winner,
  Money? winningPrice,
});

/// A contract of a software company's, as its owner sees it.
typedef SoftwareContractView = ({
  int number,
  SoftwareBuyer buyer,
  int seats,
  Money price,

  /// What it bills a month now.
  Money monthly,
  Fx floor,
  Day starts,
  Day ends,
  int renewals,
  bool ended,
});

/// One field of the software market as anyone sees it.
typedef FieldView = ({
  /// Its key in the scenario: `productivity`, `games` and so on.
  String key,

  /// Where its standard stands, and how far it rises a month.
  Fx standard,
  Fx rise,

  /// Everyone who pays for its software, and their share of the world's.
  int customers,
  Fx share,

  /// What a customer pays a month on average.
  Money referencePrice,

  /// The years over which its IPs' age doubles how hard they are to build.
  int ageing,

  /// Whether companies buy it, and what its buyers spend on it a year.
  bool business,
  Money budget,
});

/// The software market as anyone sees it.
final class SoftwareMarketView {
  SoftwareMarketView({
    required this.customers,
    required this.fields,
    required this.rivals,
    List<StartupView> Function()? startups,
  }) : _startups = startups;

  /// Everyone who pays for software, in every field.
  final int customers;

  /// Its fields, by their place in `SoftwareDef.fields`.
  final List<FieldView> fields;

  /// Every rival there ever was, by [SoftwareRivalId].
  final List<RivalView> rivals;

  final List<StartupView> Function()? _startups;

  /// Start-ups still running, and those ended in which the player held a
  /// stake, newest first; worked out when first asked for.
  late final List<StartupView> startups = _startups?.call() ?? const [];

  /// Start-up [id], if it is one of [startups].
  StartupView? startup(SoftwareRivalId id) =>
      startups.where((startup) => startup.id == id).firstOrNull;

  RivalView rival(SoftwareRivalId id) => rivals[id.index];

  /// The rivals in [field], in the order they came.
  List<RivalView> rivalsIn(int field) => [
    for (final rival in rivals)
      if (rival.field == field) rival,
  ];
}

/// A rival's standing offer for a software company.
typedef SoftwareOfferView = ({
  SoftwareRivalId rival,
  String rivalName,
  Money price,

  /// What its owner would get: their share of the price.
  Money yours,
  Day expires,

  /// Whether the rival buys the whole company, which holds nothing else;
  /// if not, the software alone, its price paid into the company.
  bool whole,
});

/// One generation of a software company's IP, as its owner sees it.
typedef IpView = ({
  int generation,
  IpStatus status,

  /// How far it stands over its field's standard.
  Fx lead,

  /// The days since its team started on it, and how much harder its age
  /// makes progress.
  int days,
  Fx ageing,

  /// What its team builds on it a month as things stand, as its owner
  /// takes them to be.
  Fx pace,

  /// What it stands at in the books.
  Money book,
  Day started,
  Day? launchedOn,
});

/// What a software company's next stage asks of it, and how far it is.
typedef StageTest = ({
  /// A year of revenue a start-up needs, at today's prices.
  Money scaleUpRevenue,

  /// The months in a row in profit a scale-up needs, and its months so far.
  int companyMonths,
  int monthsInProfit,

  /// The yearly growth a scale-up must be under.
  Fx companyGrowth,
});

/// A software company's product as its owner sees it.
final class SoftwareView {
  const SoftwareView({
    required this.id,
    required this.company,
    required this.name,
    required this.country,
    required this.field,
    required this.status,
    required this.stage,
    required this.stageSince,
    required this.test,
    required this.founded,
    required this.launchedOn,
    required this.lead,
    required this.appeal,
    required this.pace,
    required this.rise,
    required this.toLaunch,
    required this.monthsToLaunch,
    required this.ips,
    required this.effort,
    required this.monthsToPass,
    required this.bestRival,
    required this.customers,
    required this.price,
    required this.marketing,
    this.fromMarketing = 0,
    required this.referencePrice,
    required this.churn,
    required this.growth,
    required this.burnMultiple,
    required this.history,
    required this.team,
    required this.maxPeople,
    required this.wageLevel,
    required this.payroll,
    required this.office,
    required this.serving,
    required this.revenue,
    required this.monthProfit,
    required this.breakEven,
    required this.worth,
    required this.stake,
    required this.investors,
    required this.rounds,
    required this.nextRound,
    required this.nextSeries,
    required this.maxRoundShare,
    required this.offer,
    this.business = false,
    this.contracts = const [],
    this.tenders = const [],
    this.results = const [],
    this.salesCapacity = 0,
    this.bidsOpen = 0,
    this.salesEdge = Fx.zero,
    this.references = Money.zero,
    this.licences = const [],
    this.licensable = const [],
    this.royalties = Money.zero,
    this.royaltiesOwed = Money.zero,
  });

  final SoftwareId id;
  final CompanyId company;
  final String name;
  final CountryId country;

  /// Its place in `SoftwareDef.fields`.
  final int field;
  final SoftwareStatus status;

  /// Its stage and the day it reached it, and what the next asks.
  final SoftwareStage stage;
  final Day stageSince;
  final StageTest test;
  final Day founded;
  final Day? launchedOn;

  /// How far its product stands over its field's standard, and what its
  /// designers add, as its owner takes them to be.
  final Fx lead;
  final Fx appeal;

  /// What its team builds a month on the IP in use, as its owner takes
  /// them to be, against the standard's rise.
  final Fx pace;
  final Fx rise;

  /// While building: how far its level still is from what sells, and the
  /// months that takes at this pace, or null if the team builds no faster
  /// than the market moves.
  final Fx toLaunch;
  final int? monthsToLaunch;

  /// Its IP, oldest first, those retired left out.
  final List<IpView> ips;

  /// The share of its team's work on a next generation, and the months
  /// before that one passes the generation in use at this pace; null if it
  /// isn't gaining on it, or none is being built.
  final Fx effort;
  final int? monthsToPass;

  /// The best rival in its field, if any sells there.
  final RivalView? bestRival;

  final int customers;
  final Money price;
  final Money marketing;

  /// About how many new customers its marketing wins a month at its budget,
  /// as its product compares with what its field's customers use now.
  final int fromMarketing;
  final Money referencePrice;

  /// The share of its customers it loses a month, as it stands.
  final Fx churn;

  /// Its yearly growth in customers.
  final Fx growth;

  /// What its last twelve months lost for each euro of yearly revenue they
  /// added; null if it made money, or added none.
  final Fx? burnMultiple;

  /// Its months, oldest first.
  final List<SoftwareMonth> history;

  /// Its people, in the order hired.
  final List<KeyPersonView> team;
  final int maxPeople;

  /// Wages where it works against the first country's at the start: what a
  /// candidate's asking pay is multiplied by here.
  final Fx wageLevel;

  /// What its team and their offices cost a month, and the share of its
  /// revenue serving its customers costs.
  final Money payroll;
  final Money office;
  final Fx serving;

  /// What its customers pay a month, and what a month leaves it after its
  /// costs, as things stand.
  final Money revenue;
  final Money monthProfit;

  /// The customers at which a month pays its costs at this price, team and
  /// marketing.
  final int breakEven;

  /// What its company is worth, and what that rests on.
  final SoftwareWorth worth;

  /// The share of its company its owner holds, and investors.
  final Fx stake;
  final Fx investors;
  final List<FundingRound> rounds;

  /// The first day a round may be raised: today, or months after the last.
  final Day nextRound;

  /// The series of the next round its stage allows (0 the seed round, 1
  /// Series A and so on) and the most of the company it may sell; null and
  /// zero when its stage allows none.
  final int? nextSeries;
  final Fx maxRoundShare;

  /// A rival's standing offer, if any.
  final SoftwareOfferView? offer;

  /// Whether it sells to businesses, by tender. If so: its contracts,
  /// running and lately ended; its field's open tenders; the tenders
  /// lately closed there, newest first; how many tenders its sales people
  /// may bid in at once and are bidding in, the edge they give a bid; and
  /// what its running contracts bring in a year, its references.
  final bool business;
  final List<SoftwareContractView> contracts;
  final List<SoftwareTenderView> tenders;
  final List<SoftwareTenderView> results;
  final int salesCapacity;
  final int bidsOpen;
  final Fx salesEdge;
  final Money references;

  /// Its licences out and in, asked for, running and past, newest first;
  /// the named rivals whose previous generation the IP it is building may
  /// license; and what its licences bring in and cost a month as things
  /// stand.
  final List<LicenceView> licences;
  final List<LicensableView> licensable;
  final Money royalties;
  final Money royaltiesOwed;

  /// The owner's share of what the company is worth, on paper.
  Money get yourWorth => worth.worth.times(stake);

  bool get running =>
      status == SoftwareStatus.building || status == SoftwareStatus.selling;

  /// The IP its product sells, or the one being built before it sells.
  IpView? get current {
    for (final ip in ips.reversed) {
      if (ip.status == IpStatus.inUse) return ip;
    }
    return ips.firstOrNull;
  }

  /// A next generation being built beside the one in use.
  IpView? get next => status == SoftwareStatus.selling
      ? ips.where((ip) => ip.status == IpStatus.building).firstOrNull
      : null;
}

RivalView _rivalView(WorldState world, ContentDb content, SoftwareRival rival) {
  final def = content.software!;
  final market = world.softwareMarket!;
  final field = market.fields[rival.field];
  return (
    id: rival.id,
    name: rival.name,
    status: rival.status,
    customers: rival.customers,
    field: rival.field,
    share: field.customers <= 0
        ? Fx.zero
        : Fx.raw(mulDivRound(rival.customers, Fx.scale, field.customers)),
    lead: rival.level - field.standard,
    price: softwareReferencePrice(world, def, rival.field).times(rival.price),
    founded: rival.founded,
    launchedOn: rival.launchedOn,
    startup: rival.startup,
    rest: rival.rest,
    generation: rival.rest ? 0 : rival.generation,
    ipDays: rival.rest ? 0 : world.today.number - rival.ipSince.number,
  );
}

/// The software market as anyone sees it, or null if there is none.
SoftwareMarketView? softwareMarketViewOf(WorldState world, ContentDb content) {
  final def = content.software;
  final market = world.softwareMarket;
  if (def == null || market == null) return null;
  final all = market.customers;
  return SoftwareMarketView(
    customers: all,
    fields: List.unmodifiable([
      for (final (i, field) in market.fields.indexed)
        (
          key: def.fields[i].id,
          standard: field.standard,
          rise: fieldRise(def, i),
          customers: field.customers,
          share: all <= 0
              ? Fx.zero
              : Fx.raw(mulDivRound(field.customers, Fx.scale, all)),
          referencePrice: def.fields[i].business
              ? _seatPrice(world, def, i)
              : softwareReferencePrice(world, def, i),
          ageing: def.fields[i].ageing,
          business: def.fields[i].business,
          budget: field.budget,
        ),
    ]),
    rivals: List.unmodifiable([
      for (final rival in market.rivals) _rivalView(world, content, rival),
    ]),
    startups: () => startupViews(world, content),
  );
}

/// The candidates on the market for software people, at software pay in
/// the first country.
List<KeyPersonView> softwareCandidatesOf(WorldState world, ContentDb content) =>
    switch (content.software) {
      final def? => candidateViews(world, def, forSoftware: true),
      null => const [],
    };

/// [software] as its owner sees it.
SoftwareView softwareViewOf(
  WorldState world,
  ContentDb content,
  Software software,
) {
  final def = content.software!;
  final market = world.softwareMarket!;
  final today = world.today;
  final field = market.fields[software.field];
  final reference = sellsToBusinesses(def, software)
      ? _seatPrice(world, def, software.field)
      : softwareReferencePrice(world, def, software.field);
  final rise = fieldRise(def, software.field);
  final lead = software.level - field.standard;
  final power = softwareBuildPower(world, def, software.id, shown: true);
  final appeal = softwareAppeal(
    def,
    softwarePower(world, def, software.id, KeyRole.designer, shown: true),
  );
  final next = software.next;
  final share = next == null ? Fx.zero : software.effort;
  Fx paceOf(SoftwareIp ip, Fx power) => softwareProgress(
    def,
    power,
    ip.level - field.standard,
    age: ageFactor(def, software.field, ipAge(ip, today)),
  );
  final currentPace = paceOf(software.current, power * (Fx.one - share));
  final nextPace = next == null ? Fx.zero : paceOf(next, power * share);
  final toLaunch = software.status == SoftwareStatus.building
      ? field.standard - def.launchGap - software.level
      : Fx.zero;
  final gaining = currentPace - rise;
  final monthsToLaunch = software.status != SoftwareStatus.building
      ? 0
      : toLaunch <= Fx.zero
      ? 1
      : gaining <= Fx.zero
      ? null
      : (toLaunch.raw + gaining.raw - 1) ~/ gaining.raw;
  int? monthsToPass;
  if (next != null) {
    final gap = software.current.level - next.level;
    final closing = nextPace - currentPace;
    monthsToPass = gap <= Fx.zero
        ? 1
        : closing <= Fx.zero
        ? null
        : (gap.raw + closing.raw - 1) ~/ closing.raw;
  }
  final level = softwareWageLevel(world, content, software.country);
  final people = softwarePeople(world, software.id);
  final payroll = softwarePayroll(world, content, def, software);
  final office = softwareOffice(world, def, software);
  final revenue = softwareRevenue(world, def, software);
  final selling = software.status == SoftwareStatus.selling;
  final business = sellsToBusinesses(def, software);
  final monthProfit = softwareMonthProfit(world, content, def, software);
  final perCustomer = business
      ? Money.zero
      : software.price - software.price.times(def.serving);
  final costs = payroll + office + software.marketing;
  final breakEven = perCustomer <= Money.zero
      ? 0
      : (costs.cents + perCustomer.cents - 1) ~/ perCustomer.cents;
  final last = software.rounds.lastOrNull;
  final company = world.companies[software.company.index];
  final offer = software.offer;
  final round = nextRound(def, software);
  final best = bestRival(market, software.field);
  return SoftwareView(
    id: software.id,
    company: software.company,
    name: software.name,
    country: software.country,
    field: software.field,
    status: software.status,
    stage: software.stage,
    stageSince: software.stageSince,
    test: (
      scaleUpRevenue: def.scaleUpRevenue.times(world.macro.priceIndex),
      companyMonths: def.companyMonths,
      monthsInProfit: monthsInProfit(software),
      companyGrowth: def.companyGrowth,
    ),
    founded: software.founded,
    launchedOn: software.launchedOn,
    lead: lead,
    appeal: appeal,
    pace: currentPace,
    rise: rise,
    toLaunch: toLaunch,
    monthsToLaunch: monthsToLaunch,
    ips: List.unmodifiable([
      for (final ip in software.ips)
        if (ip.status != IpStatus.retired)
          (
            generation: ip.generation,
            status: ip.status,
            lead: ip.level - field.standard,
            days: ipAge(ip, today),
            ageing: ageFactor(def, software.field, ipAge(ip, today)),
            pace: identical(ip, next) ? nextPace : currentPace,
            book: ip.book,
            started: ip.started,
            launchedOn: ip.launchedOn,
          ),
    ]),
    effort: share,
    monthsToPass: monthsToPass,
    bestRival: best == null ? null : _rivalView(world, content, best),
    customers: software.customers,
    price: software.price,
    marketing: software.marketing,
    fromMarketing: selling
        ? softwareWon(
            def,
            softwareReach(def, software.field, software.marketing),
            softwareDraw(
              def,
              software.field,
              lead + appeal,
              software.price,
              reference,
            ),
            softwareUsualOf(
              def,
              software.field,
              softwareProducts(world, def, software.field, reference),
              reference,
            ),
          )
        : 0,
    referencePrice: reference,
    churn: softwareChurn(
      def,
      software.field,
      lead + appeal,
      software.price,
      reference,
    ),
    growth: softwareGrowth(software),
    burnMultiple: _burnMultiple(software),
    history: List.unmodifiable(software.history),
    team: List.unmodifiable([
      for (final person in people)
        KeyPersonView(
          id: person.id,
          name: person.name,
          role: person.role,
          level: person.shownLevel(def.revealMonths),
          known: person.knownAfter(def.revealMonths),
          salary: softwareSalary(def, person, level),
          since: person.since,
          monthsWorked: person.monthsWorked,
        ),
    ]),
    maxPeople: def.maxPeople,
    wageLevel: level,
    payroll: payroll,
    office: office,
    serving: softwareServing(def, software),
    revenue: revenue,
    monthProfit: monthProfit,
    breakEven: breakEven,
    worth: softwareWorth(world, content, def, software),
    stake: software.stake,
    investors: software.investors,
    rounds: List.unmodifiable(software.rounds),
    nextRound: last == null
        ? world.today
        : _monthsAfter(last.day, def.roundMonths, world.today),
    nextSeries: round?.series,
    maxRoundShare: round?.share ?? Fx.zero,
    business: business,
    contracts: business
        ? List.unmodifiable([
            for (final contract in market.contracts.reversed)
              if (contract.software == software.id)
                (
                  number: contract.number,
                  buyer: contract.buyer,
                  seats: contract.current,
                  price: contract.price,
                  monthly: contract.monthly,
                  floor: contract.floor,
                  starts: contract.starts,
                  ends: contract.ends,
                  renewals: contract.renewals,
                  ended: !contract.runsOn(world.today),
                ),
          ])
        : const [],
    tenders: business
        ? List.unmodifiable([
            for (final tender in market.tenders)
              if (tender.isOpen && tender.field == software.field)
                _tenderView(tender),
          ])
        : const [],
    results: business
        ? List.unmodifiable([
            for (final tender in market.tenders.reversed)
              if (!tender.isOpen && tender.field == software.field)
                _tenderView(tender),
          ])
        : const [],
    salesCapacity: softwareSalesCapacity(world, software.id),
    bidsOpen: softwareBidsOpen(market, software.id),
    salesEdge: softwareSalesEdge(world, def, software.id, shown: true),
    references: softwareReferences(world, software.id),
    licences: licenceViews(world, content, software),
    licensable: licensableViews(world, content, software),
    royalties: softwareRoyalties(world, def, software),
    royaltiesOwed: softwareRoyaltiesOwed(world, def, software),
    offer: offer == null || !company.isActive
        ? null
        : (
            rival: offer.rival,
            rivalName: market.rivals[offer.rival.index].name,
            price: offer.price,
            yours: offer.price.times(software.stake),
            expires: offer.expires,
            whole: holdsSoftwareAlone(world, software.company),
          ),
  );
}

/// What [software]'s last twelve months lost for each euro of yearly
/// revenue they added, from its record; null if they made money or added
/// no revenue.
Fx? _burnMultiple(Software software) {
  final history = software.history;
  if (history.length < 2) return null;
  final from = history.length > 12 ? history.length - 13 : 0;
  var burnt = Money.zero;
  for (var i = from + 1; i < history.length; i++) {
    burnt -= history[i].profit;
  }
  final added = (history.last.revenue - history[from].revenue).timesInt(12);
  if (burnt <= Money.zero || added <= Money.zero) return null;
  return Fx.raw(mulDivRound(burnt.cents, Fx.scale, added.cents));
}

/// The first day [months] calendar months after [day]'s month, or [today]
/// if that is already past.
Day _monthsAfter(Day day, int months, Day today) {
  final target = monthOf(day) + months;
  if (monthOf(today) >= target) return today;
  return firstOfMonth(target);
}

SoftwareTenderView _tenderView(SoftwareTender tender) => (
  number: tender.number,
  field: tender.field,
  buyer: tender.buyer,
  seats: tender.seats,
  months: tender.months,
  floor: tender.floor,
  reference: tender.reference,
  references: tender.references,
  opens: tender.opens,
  closes: tender.closes,
  renewal: tender.renewal,
  status: tender.status,
  bidSoftware: tender.bidSoftware,
  bidPrice: tender.bidPrice,
  winner: tender.winner,
  winningPrice: tender.winningPrice,
);

/// A business field's price a seat a month today.
Money _seatPrice(WorldState world, SoftwareDef def, int field) => def
    .business!
    .seatPrice
    .times(def.fields[field].price)
    .times(world.macro.priceIndex);
