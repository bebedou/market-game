import '../accounting/ledger.dart';
import '../content/content_db.dart';
import '../content/software_def.dart';
import '../core/calendar.dart';
import '../core/exp_neg.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/safe_int.dart';
import 'factory.dart' show FactoryStatus;
import 'stocks.dart';
import 'software.dart';
import 'software_tenders.dart';
import 'startup_rules.dart' show holdsStakes;
import 'store.dart' show StoreStatus;
import 'talent.dart';
import 'world_state.dart';

/// The key people building [software], in the order hired.
List<KeyPerson> softwarePeople(WorldState world, SoftwareId software) => [
  for (final person in world.keyPeople)
    if (person.status == KeyStatus.employed && person.software == software)
      person,
];

/// What a team of [powers] adds up to: the best counts in full, and each
/// next one [decay] of the one before, as more people must agree on more.
Fx teamPower(List<Fx> powers, Fx decay) {
  final sorted = List.of(powers)..sort((a, b) => b.raw.compareTo(a.raw));
  var total = Fx.zero;
  var weight = Fx.one;
  for (final power in sorted) {
    total += power * weight;
    weight = weight * decay;
  }
  return total;
}

/// What [software]'s people of [role] add up to, at their true levels or,
/// with [shown], as their employer takes them to be.
Fx softwarePower(
  WorldState world,
  SoftwareDef def,
  SoftwareId software,
  KeyRole role, {
  bool shown = false,
}) => teamPower([
  for (final person in softwarePeople(world, software))
    if (person.role == role)
      def
          .levels[shown ? person.shownLevel(def.revealMonths) : person.level]
          .power,
], def.decay);

/// What [software]'s whole team builds with: its engineers in full and its
/// designers at [SoftwareDef.designerBuild], the best first; its sales
/// people build nothing.
Fx softwareBuildPower(
  WorldState world,
  SoftwareDef def,
  SoftwareId software, {
  bool shown = false,
}) => teamPower([
  for (final person in softwarePeople(world, software))
    if (person.role != KeyRole.sales)
      def
              .levels[shown
                  ? person.shownLevel(def.revealMonths)
                  : person.level]
              .power *
          (person.role == KeyRole.designer ? def.designerBuild : Fx.one),
], def.decay);

/// The level a month of [power]'s work adds to a product [lead] ahead of
/// the standard: less the further ahead it is, and the older its IP, as
/// [age] (see `ageFactor`) has it.
Fx softwareProgress(SoftwareDef def, Fx power, Fx lead, {Fx age = Fx.one}) {
  final ahead = lead > Fx.zero ? lead : Fx.zero;
  return (power * def.progress).div((Fx.one + def.hardness * ahead) * age);
}

/// How many days [ip] has been in use by [today]: none while it is being
/// built, so a first version or a next generation builds on a new IP.
int ipAge(SoftwareIp ip, Day today) => switch (ip.launchedOn) {
  final launched? => today.number - launched.number,
  null => 0,
};

/// What designers of [power] add to a product, as lead.
Fx softwareAppeal(SoftwareDef def, Fx power) => power * def.appeal;

/// e to the power of [x], kept between e^-[limit] and e^[limit].
Fx expSigned(Fx x, Fx limit) {
  final kept = x > limit
      ? limit
      : x < -limit
      ? -limit
      : x;
  return kept.isNegative ? expNeg(-kept) : Fx.one.div(expNeg(kept));
}

/// How strongly a product [edge] ahead (its lead and its appeal) draws the
/// customers in [field] who change products.
Fx softwarePull(SoftwareDef def, int field, Fx edge) {
  var x = def.draw * def.fields[field].draw * edge;
  if (x > def.drawCap) x = def.drawCap;
  if (x < def.drawFloor) x = def.drawFloor;
  return x.isNegative ? expNeg(-x) : Fx.one.div(expNeg(x));
}

/// [price] against the market's [reference], kept between a quarter and
/// four times.
Fx _priceRatio(Money price, Money reference) {
  if (price <= Money.zero || reference <= Money.zero) return Fx.one;
  var ratio = Fx.raw(mulDivRound(price.cents, Fx.scale, reference.cents));
  if (ratio < const Fx.raw(2500)) ratio = const Fx.raw(2500);
  if (ratio > const Fx.raw(40000)) ratio = const Fx.raw(40000);
  return ratio;
}

/// How a product at [price] draws against one at its field's
/// [reference]: in proportion to how much cheaper it is, as far as
/// [SoftwareDef.priceElasticity] has it, and never less than a tenth.
Fx softwarePriceDraw(SoftwareDef def, Money price, Money reference) {
  final cheaper = Fx.one.div(_priceRatio(price, reference));
  final draw = Fx.one + def.priceElasticity * (cheaper - Fx.one);
  return draw < const Fx.raw(1000) ? const Fx.raw(1000) : draw;
}

/// The share of its customers a product in [field] [edge] ahead at [price]
/// loses a month: more at a price over its field's, by the square root of
/// how far over.
Fx softwareChurn(
  SoftwareDef def,
  int field,
  Fx edge,
  Money price,
  Money reference,
) {
  final kept = expSigned(-(def.churnSteepness * edge), Fx.fromInt(3));
  final dearer = Fx.raw(isqrt(_priceRatio(price, reference).raw * Fx.scale));
  var churn = def.churn * def.fields[field].churn * kept * dearer;
  if (churn < def.minChurn) churn = def.minChurn;
  if (churn > def.maxChurn) churn = def.maxChurn;
  return churn;
}

/// How many people a product in [field] reaches a month spending
/// [marketing]: each euro more reaches fewer.
int softwareReach(SoftwareDef def, int field, Money marketing) =>
    marketing > Money.zero
    ? mulDivRound(
        isqrt(marketing.cents) * isqrt(def.marketingScale.cents),
        def.fields[field].reach.raw,
        Fx.scale,
      )
    : 0;

/// How strongly a product in [field] [edge] ahead at [price] draws those
/// choosing: its pull times its price's draw.
Fx softwareDraw(
  SoftwareDef def,
  int field,
  Fx edge,
  Money price,
  Money reference,
) => softwarePull(def, field, edge) * softwarePriceDraw(def, price, reference);

/// A product of the software market as the month's turn weighs it: its
/// customers, its edge (its lead and its appeal), its price and its
/// marketing, and whether it sells.
typedef SoftwareProduct = ({
  int customers,
  Fx edge,
  Money price,
  Money marketing,
  bool selling,
});

/// Every product of [world]'s software market, rivals then players', at
/// [field]'s [reference] price: those of other fields don't sell in it.
List<SoftwareProduct> softwareProducts(
  WorldState world,
  SoftwareDef def,
  int field,
  Money reference,
) {
  final market = world.softwareMarket!;
  final standard = market.fields[field].standard;
  final SoftwareProduct none = (
    customers: 0,
    edge: Fx.zero,
    price: reference,
    marketing: Money.zero,
    selling: false,
  );
  return [
    for (final rival in market.rivals)
      rival.selling && rival.field == field
          ? (
              customers: rival.customers,
              edge: rival.level - standard + rival.appeal,
              price: reference.times(rival.price),
              marketing:
                  reference
                      .timesInt(rival.customers)
                      .times(rival.marketingShare) +
                  rival.marketingBudget,
              selling: true,
            )
          : none,
    for (final software in world.software)
      software.status == SoftwareStatus.selling && software.field == field
          ? (
              customers: software.customers,
              edge:
                  software.level -
                  standard +
                  softwareAppeal(
                    def,
                    softwarePower(world, def, software.id, KeyRole.designer),
                  ),
              price: software.price,
              marketing: software.marketing,
              selling: true,
            )
          : none,
  ];
}

/// What the selling [products]' customers in [field] use draws on
/// average, each counted by its customers; one in a field without any.
Fx softwareUsualOf(
  SoftwareDef def,
  int field,
  List<SoftwareProduct> products,
  Money reference,
) {
  final all = products.fold(
    0,
    (sum, product) => product.selling ? sum + product.customers : sum,
  );
  if (all <= 0) return Fx.one;
  var usual = 0;
  for (final product in products) {
    if (!product.selling) continue;
    final draw = softwareDraw(
      def,
      field,
      product.edge,
      product.price,
      reference,
    );
    usual += partsOf(product.customers, all) * draw.raw;
  }
  final mean = Fx.raw(usual ~/ 100000);
  return mean > Fx.zero ? mean : Fx.one;
}

/// The customers [reach] people win a month for a product that [draw]s
/// against the market's [usual]. An advert carries how a product compares
/// less than its customers do: by the square root of its draw against the
/// usual.
int softwareWon(SoftwareDef def, int reach, Fx draw, Fx usual) {
  if (reach <= 0 || draw <= Fx.zero) return 0;
  final against = mulDivRound(draw.raw, Fx.scale, usual.raw);
  final carried = isqrt(against * Fx.scale);
  return mulDivRound(reach, carried, Fx.scale) ~/ def.reachPerCustomer;
}

/// What a customer in [field] pays a month on average, at today's prices.
Money softwareReferencePrice(WorldState world, SoftwareDef def, int field) =>
    def.price.times(def.fields[field].price).times(world.macro.priceIndex);

/// What the economy's demand stands at for the world market: the shared
/// cycle's regime, or the first country's.
Fx softwareDemand(WorldState world, ContentDb content) {
  final regime = world.cycle?.regime ?? world.macro.regime;
  return content.macro.regimes[regime.index].demand;
}

/// Wages in [country] against the first country's at the start.
Fx softwareWageLevel(WorldState world, ContentDb content, CountryId country) =>
    world.macroOf(country).wageIndex * content.countries[country.index].service;

/// What [person] asks a month as software people go, at [wageLevel].
Money softwareSalary(SoftwareDef def, KeyPerson person, Fx wageLevel) =>
    def.levels[person.repute].salary.times(wageLevel);

/// What [software]'s team costs a month.
Money softwarePayroll(
  WorldState world,
  ContentDb content,
  SoftwareDef def,
  Software software,
) {
  final level = softwareWageLevel(world, content, software.country);
  return softwarePeople(
    world,
    software.id,
  ).fold(Money.zero, (sum, person) => sum + softwareSalary(def, person, level));
}

/// Whether [software] sells to businesses, by tender, not to consumers.
bool sellsToBusinesses(SoftwareDef def, Software software) =>
    def.fields[software.field].business;

/// What [software] bills a month as things stand: its customers at its
/// price, or, sold to businesses, its contracts running today.
Money softwareRevenue(WorldState world, SoftwareDef def, Software software) {
  if (!sellsToBusinesses(def, software)) {
    return software.price.timesInt(software.customers);
  }
  final today = world.today;
  var revenue = Money.zero;
  for (final contract in world.softwareMarket!.contracts) {
    if (contract.software == software.id && contract.runsOn(today)) {
      revenue += contract.monthly;
    }
  }
  return revenue;
}

/// The share of its revenue serving [software]'s customers costs: its
/// implementation and support, sold to businesses.
Fx softwareServing(SoftwareDef def, Software software) =>
    sellsToBusinesses(def, software) && def.business != null
    ? def.business!.serving
    : def.serving;

/// What a month leaves [software] after its costs, as things stand: what
/// it bills less serving its customers, its marketing once selling, its
/// office and its team.
Money softwareMonthProfit(
  WorldState world,
  ContentDb content,
  SoftwareDef def,
  Software software,
) {
  final revenue = softwareRevenue(world, def, software);
  final marketing = software.status == SoftwareStatus.selling
      ? software.marketing
      : Money.zero;
  return revenue -
      revenue.times(softwareServing(def, software)) -
      marketing -
      softwareOffice(world, def, software) -
      softwarePayroll(world, content, def, software) +
      softwareRoyalties(world, def, software) -
      softwareRoyaltiesOwed(world, def, software);
}

/// What a business field's rivals named [rival]'s name bill a year: their
/// share, among the field's rivals by the scenario's shares, of what its
/// buyers spend beyond the contracts of the players' software and of
/// start-ups. Start-ups have no share: they bill their contracts.
Money businessRivalYear(
  WorldState world,
  SoftwareDef def,
  SoftwareRival rival,
) {
  final market = world.softwareMarket!;
  final field = rival.field;
  if (!def.fields[field].business || !rival.selling) return Money.zero;
  var players = Money.zero;
  for (final contract in market.contracts) {
    if (contract.field == field && contract.runsOn(world.today)) {
      players += contract.monthly.timesInt(12);
    }
  }
  var held = market.fields[field].budget - players;
  if (held.isNegative) held = Money.zero;
  var all = Fx.zero;
  var mine = Fx.zero;
  for (final other in def.rivals) {
    if (other.field != field) continue;
    all += other.share;
    if (other.name == rival.name && other.rest == rival.rest) {
      mine = other.share;
    }
  }
  if (all <= Fx.zero || rival.startup) return Money.zero;
  return Money(mulDivRound(held.cents, mine.raw, all.raw));
}

/// What [rival] bills a month as things stand: its customers at its price
/// against its field's reference; in a business field, a named vendor's
/// share of what buyers spend a year, or a start-up's contracts.
Money rivalMonthRevenue(
  WorldState world,
  SoftwareDef def,
  SoftwareRival rival,
) {
  if (!rival.selling) return Money.zero;
  if (!def.fields[rival.field].business) {
    return softwareReferencePrice(
      world,
      def,
      rival.field,
    ).times(rival.price).timesInt(rival.customers);
  }
  if (!rival.startup) {
    return Money(businessRivalYear(world, def, rival).cents ~/ 12);
  }
  var revenue = Money.zero;
  for (final contract in world.softwareMarket!.contracts) {
    if (contract.rival == rival.id && contract.runsOn(world.today)) {
      revenue += contract.monthly;
    }
  }
  return revenue;
}

/// What [software] is paid a month in royalties on its IP licensed out, as
/// things stand: each licensee's revenue at its royalty.
Money softwareRoyalties(WorldState world, SoftwareDef def, Software software) {
  final market = world.softwareMarket!;
  var royalties = Money.zero;
  for (final licence in market.licences) {
    if (!licence.outward ||
        !licence.running ||
        licence.software != software.id) {
      continue;
    }
    final rival = market.rivals[licence.rival.index];
    royalties += rivalMonthRevenue(world, def, rival).times(licence.royalty);
  }
  return royalties;
}

/// What [software] pays a month in royalties on IP it licensed in: its
/// own revenue at the royalty.
Money softwareRoyaltiesOwed(
  WorldState world,
  SoftwareDef def,
  Software software,
) {
  var owed = Money.zero;
  for (final licence in world.softwareMarket!.licences) {
    if (licence.outward ||
        !licence.running ||
        licence.software != software.id) {
      continue;
    }
    owed += softwareRevenue(world, def, software).times(licence.royalty);
  }
  return owed;
}

Money softwareOffice(WorldState world, SoftwareDef def, Software software) =>
    def.office
        .timesInt(softwarePeople(world, software.id).length)
        .times(world.macroOf(software.country).priceIndex);

/// The best rival selling in [field], by its lead; null if none is.
SoftwareRival? bestRival(SoftwareMarket market, int field) {
  SoftwareRival? best;
  for (final rival in market.rivals) {
    if (!rival.selling || rival.rest || rival.field != field) continue;
    if (best == null || rival.level > best.level) best = rival;
  }
  return best;
}

/// The lead of the best rival selling in [field], or zero if none is.
Fx bestRivalLead(SoftwareMarket market, int field) =>
    switch (bestRival(market, field)) {
      final rival? => rival.level - market.fields[field].standard,
      null => Fx.zero,
    };

/// [field]'s yearly growth in customers in a normal year, with
/// [customers] already: [SoftwareDef.growth] slowing in proportion as they
/// fill its share of the market's [SoftwareDef.ceiling], none at or past
/// it.
Fx softwareTrend(SoftwareDef def, int field, int customers) {
  final ceiling = mulDivRound(
    def.ceiling,
    def.fields[field].share.raw,
    Fx.scale,
  );
  if (ceiling <= 0 || customers >= ceiling) return Fx.zero;
  return def.growth *
      Fx.raw(mulDivRound(ceiling - customers, Fx.scale, ceiling));
}

/// [software]'s yearly growth in customers, from its record: against a
/// year before, or, younger, against its first month with customers,
/// scaled to a year. Zero with too little to go on.
Fx softwareGrowth(Software software) =>
    historyGrowth(software.history, software.customers);

/// Yearly growth to [now] customers from a [history] of months, as
/// [softwareGrowth] has it.
Fx historyGrowth(List<SoftwareMonth> history, int now) {
  if (history.isEmpty || now <= 0) return Fx.zero;
  final back = history.length >= 13 ? history.length - 13 : 0;
  var from = back;
  while (from < history.length && history[from].customers <= 0) {
    from++;
  }
  if (from >= history.length) return Fx.zero;
  final then = history[from].customers;
  final months = history.length - from;
  if (months <= 0) return Fx.zero;
  final ratio = Fx.raw(mulDivRound(now, Fx.scale, then)) - Fx.one;
  return months >= 12 ? ratio : Fx.raw(mulDivRound(ratio.raw, 12, months));
}

/// What [software]'s company is worth, and what that rests on.
typedef SoftwareWorth = ({
  /// The whole company: its business plus its cash, less what it owes.
  Money worth,

  /// Its business alone, as its stage has investors value it.
  Money business,

  /// A year of what its customers pay now.
  Money yearRevenue,
  Fx growth,

  /// What a year's revenue is multiplied by.
  Fx multiple,

  /// What investors pay for its team, before it sells much.
  Money team,

  /// Its intellectual property at cost, less amortisation: a start-up's
  /// investors count it beside its team.
  Money ip,

  /// Its last twelve months' profit, and what a company's is multiplied by.
  Money yearProfit,
  Fx profitMultiple,
});

/// What [software]'s company is worth today, by its stage:
///
/// * a start-up: its team, as [SoftwareDef.teamMonths] of its pay times how
///   much faster than its field's standard it builds, plus its IP at cost;
///   or its revenue's value, if more;
/// * a scale-up: a year's revenue times a multiple that grows with its
///   growth and falls with the economy; or its team, if more;
/// * a company: a year's profit times a multiple that grows with its
///   growth, never less than a year's revenue at [SoftwareDef.minMultiple],
///   phased in from its scale-up's valuation over [SoftwareDef.phaseMonths];
///
/// plus what its company owns besides its IP, less what it owes.
SoftwareWorth softwareWorth(
  WorldState world,
  ContentDb content,
  SoftwareDef def,
  Software software,
) {
  final company = world.companies[software.company.index];
  final field = software.field;
  return worthByStage(
    world,
    content,
    def,
    field: field,
    stage: software.stage,
    stageSince: software.stageSince,
    yearRevenue:
        (softwareRevenue(world, def, software) +
                softwareRoyalties(world, def, software))
            .timesInt(12),
    growth: softwareGrowth(software),
    power: softwareBuildPower(world, def, software.id, shown: true),
    lead: software.level - world.softwareMarket!.fields[field].standard,
    age: ageFactor(def, field, ipAge(software.current, world.today)),
    payroll: software.running
        ? softwarePayroll(world, content, def, software)
        : Money.zero,
    ip: software.ipBook,
    yearProfit: softwareYearProfit(software),
    // What was paid for a start-up bought beyond its IP and cash is in its
    // business's value already.
    others:
        company.accounts.netAssets -
        company.accounts[AccountKind.intangibles] -
        company.accounts[AccountKind.businessAssets],
  );
}

/// What a software company in [field] is worth at [stage], reached
/// [stageSince], on its [yearRevenue] growing by [growth], its team
/// building with [power] (as its investors take it) a product [lead] ahead
/// on an IP [age] (see `ageFactor`) costing [payroll] a month (nothing
/// once it has stopped), its [ip] at cost and its [yearProfit]; plus
/// [others], what it owns besides its IP less what it owes. See
/// [softwareWorth].
SoftwareWorth worthByStage(
  WorldState world,
  ContentDb content,
  SoftwareDef def, {
  required int field,
  required SoftwareStage stage,
  required Day stageSince,
  required Money yearRevenue,
  required Fx growth,
  required Fx power,
  required Fx lead,
  required Fx age,
  required Money payroll,
  required Money ip,
  required Money yearProfit,
  required Money others,
}) {
  final rising = growth > Fx.zero ? growth : Fx.zero;
  final economy =
      Fx.one + def.valuationCycle * (softwareDemand(world, content) - Fx.one);
  final cycle = economy > Fx.zero ? economy : Fx.zero;
  var multiple = def.baseMultiple + def.growthMultiple * rising;
  if (multiple > def.maxMultiple) multiple = def.maxMultiple;
  multiple = multiple * cycle;
  if (multiple < def.minMultiple) multiple = def.minMultiple;
  // Investors judge the team by its record: how much faster than the
  // standard it builds.
  final rise = fieldRise(def, field);
  final pace = softwareProgress(def, power, lead, age: age);
  var faster = pace <= rise ? Fx.zero : (pace - rise).div(rise);
  if (faster > def.teamPaceCap) faster = def.teamPaceCap;
  final team = faster > Fx.zero
      ? payroll.timesInt(def.teamMonths).times(faster)
      : Money.zero;
  final sales = yearRevenue.times(multiple);
  var profitMultiple = def.profitMultiple + def.profitGrowthMultiple * rising;
  if (profitMultiple > def.maxProfitMultiple) {
    profitMultiple = def.maxProfitMultiple;
  }
  profitMultiple = profitMultiple * cycle;
  if (profitMultiple < def.minProfitMultiple) {
    profitMultiple = def.minProfitMultiple;
  }
  final growing = sales > team ? sales : team;
  final Money business;
  switch (stage) {
    case SoftwareStage.startUp:
      final early = team + ip;
      business = sales > early ? sales : early;
    case SoftwareStage.scaleUp:
      business = growing;
    case SoftwareStage.company:
      final earned = yearProfit.times(profitMultiple);
      final floor = yearRevenue.times(def.minMultiple);
      final mature = earned > floor ? earned : floor;
      final months = monthsBetween(stageSince, world.today);
      business = months >= def.phaseMonths
          ? mature
          : growing +
                Money(
                  mulDivRound(
                    (mature - growing).cents,
                    months,
                    def.phaseMonths,
                  ),
                );
  }
  final worth = business + others;
  return (
    worth: worth > Money.zero ? worth : Money.zero,
    business: business,
    yearRevenue: yearRevenue,
    growth: growth,
    multiple: multiple,
    team: team,
    ip: ip,
    yearProfit: yearProfit,
    profitMultiple: profitMultiple,
  );
}

/// Whole calendar months from [from] to [to].
int monthsBetween(Day from, Day to) {
  final months =
      (to.date.year - from.date.year) * 12 + to.date.month - from.date.month;
  return months > 0 ? months : 0;
}

/// What [software]'s last twelve months left it, from its record: fewer
/// months scaled to a year.
Money softwareYearProfit(Software software) =>
    historyYearProfit(software.history);

/// What the last twelve of [history]'s months left, fewer scaled to a
/// year.
Money historyYearProfit(List<SoftwareMonth> history) {
  if (history.isEmpty) return Money.zero;
  final from = history.length > 12 ? history.length - 12 : 0;
  var total = Money.zero;
  for (var i = from; i < history.length; i++) {
    total += history[i].profit;
  }
  final months = history.length - from;
  return months >= 12 ? total : Money(mulDivRound(total.cents, 12, months));
}

/// The months in a row, the latest last, [software] ended in profit.
int monthsInProfit(Software software) =>
    historyMonthsInProfit(software.history);

/// The months in a row, the latest last, [history] ended in profit.
int historyMonthsInProfit(List<SoftwareMonth> history) {
  var months = 0;
  for (var i = history.length - 1; i >= 0; i--) {
    if (history[i].profit <= Money.zero) break;
    months++;
  }
  return months;
}

/// The stage [software]'s numbers have earned it on [world]'s today, never
/// one before the stage it is at: a scale-up once a year of its revenue
/// comes to [SoftwareDef.scaleUpRevenue] at today's prices, a company once
/// [SoftwareDef.companyMonths] months in profit with its growth under
/// [SoftwareDef.companyGrowth], or once [listed].
SoftwareStage earnedStage(
  WorldState world,
  SoftwareDef def,
  Software software, {
  bool listed = false,
}) {
  return stageEarned(
    world,
    def,
    stage: software.stage,
    selling: software.status == SoftwareStatus.selling,
    monthRevenue: softwareRevenue(world, def, software),
    history: software.history,
    growth: softwareGrowth(software),
    listed: listed,
  );
}

/// The stage a company at [stage] has earned, as [earnedStage] has it,
/// [selling] or not, billing [monthRevenue] with [history] behind it and
/// growing by [growth].
SoftwareStage stageEarned(
  WorldState world,
  SoftwareDef def, {
  required SoftwareStage stage,
  required bool selling,
  required Money monthRevenue,
  required List<SoftwareMonth> history,
  required Fx growth,
  bool listed = false,
}) {
  if (stage == SoftwareStage.startUp &&
      selling &&
      monthRevenue.timesInt(12) >=
          def.scaleUpRevenue.times(world.macro.priceIndex)) {
    stage = SoftwareStage.scaleUp;
  }
  if (stage == SoftwareStage.scaleUp &&
      (listed ||
          (historyMonthsInProfit(history) >= def.companyMonths &&
              growth < def.companyGrowth))) {
    stage = SoftwareStage.company;
  }
  return stage;
}

/// [software]'s next funding round: its series (0 the seed round, 1 Series
/// A and so on) and the most of its company it may sell; null when its
/// stage allows no more. A start-up raises the first
/// [SoftwareDef.startupRounds] series, a scale-up the rest from the first
/// beyond those, a company none.
({int series, Fx share})? nextRound(SoftwareDef def, Software software) =>
    roundAfter(def, software.stage, software.rounds);

/// The round a company at [stage] that raised [rounds] may raise next, as
/// [nextRound] has it.
({int series, Fx share})? roundAfter(
  SoftwareDef def,
  SoftwareStage stage,
  List<FundingRound> rounds,
) {
  if (stage == SoftwareStage.company) return null;
  var series = switch (rounds.lastOrNull) {
    final last? => last.series + 1,
    null => 0,
  };
  final scaling = stage == SoftwareStage.scaleUp;
  if (scaling && series < def.startupRounds) series = def.startupRounds;
  final limit = scaling ? def.roundShares.length : def.startupRounds;
  if (series >= limit) return null;
  return (series: series, share: def.roundShares[series]);
}

/// The share of [software]'s team's work going into IP still being built,
/// and so onto its company's books: all of it before its first version
/// sells, its [Software.effort] while a next generation is built, none
/// otherwise.
Fx buildingShare(Software software) => switch (software.status) {
  SoftwareStatus.building => Fx.one,
  SoftwareStatus.selling when software.next != null => software.effort,
  _ => Fx.zero,
};

/// What investors put in for [share] of [software]'s company after the
/// round, which is worth [worth] before it.
Money roundMoney(Money worth, Fx share) {
  if (share <= Fx.zero || share >= Fx.one) return Money.zero;
  return Money(mulDivRound(worth.cents, share.raw, (Fx.one - share).raw));
}

/// The months a company's cash lasts at its last month's loss, or null if
/// it isn't losing money.
int? runwayMonths(Money cash, Money monthlyLoss) {
  if (monthlyLoss <= Money.zero) return null;
  if (cash <= Money.zero) return 0;
  return cash.cents ~/ monthlyLoss.cents;
}

/// The software product in [company], if it holds one.
Software? softwareOf(WorldState world, CompanyId company) {
  for (final software in world.software) {
    if (software.company == company) return software;
  }
  return null;
}

/// The share of [company]'s payouts its owner gets: all of it, but for a
/// software company with outside investors.
Fx ownerShare(WorldState world, CompanyId company) {
  // Listed, the player's part is what their holding keeps.
  final market = world.stocks;
  if (market != null) {
    for (final (i, stock) in market.stocks.indexed) {
      if (stock.own?.company != company.index || !stock.running) continue;
      final units = market.unitsOf(i, holdingOwner);
      return Fx.raw(mulDivRound(units, Fx.scale, stock.shares));
    }
  }
  return softwareOf(world, company)?.stake ?? Fx.one;
}

/// Splits [amount] paid out by [company] between its owner and outside
/// investors, who are beyond the simulation: returns the owner's part,
/// having paid the investors theirs with [reason] from [account].
Money payInvestors(
  WorldState world,
  Ledger ledger,
  CompanyId company,
  Money amount,
  AccountKind account,
  EntryReason reason,
) {
  final stake = ownerShare(world, company);
  if (stake >= Fx.one || amount <= Money.zero) return amount;
  final owners = amount.times(stake);
  final investors = amount - owners;
  if (investors > Money.zero) {
    ledger.pay(
      payer: world.companies[company.index],
      payerAccount: account,
      payee: world.elsewhere,
      payeeAccount: AccountKind.revenue,
      amount: investors,
      reason: reason,
    );
  }
  return owners;
}

/// Whether [company] holds a software product, and so may hold nothing
/// else.
bool holdsSoftware(WorldState world, CompanyId company) =>
    softwareOf(world, company) != null;

/// Whether [company] holds its software and nothing else beside it: no
/// shop of any scale, no plant, no subsidiary and no shares. Only such a
/// company is bought whole by a rival, and priced by its software alone.
bool holdsSoftwareAlone(WorldState world, CompanyId company) {
  if (!holdsSoftware(world, company)) return false;
  for (final store in world.stores) {
    if (store.company == company && store.status != StoreStatus.closed) {
      return false;
    }
  }
  for (final factory in world.factories) {
    if (factory.company == company && factory.status != FactoryStatus.closed) {
      return false;
    }
  }
  for (final district in world.sleepers) {
    if (district.shops.any((shop) => shop.company == company)) return false;
  }
  if (world.national case final national?) {
    for (final country in national.countries) {
      if (country.blocks.any((block) => block.company == company)) {
        return false;
      }
    }
  }
  for (final other in world.companies) {
    if (other.parent == company && other.isActive) return false;
  }
  if (holdsStakes(world, company.index)) return false;
  return world.stocks?.holdings.every(
        (holding) => holding.owner != company.index,
      ) ??
      true;
}

/// [amount] shared out by [weights], each share rounded down. Worked in
/// big integers, exact on every platform, since a market's weights run to
/// trillions and the smallest product must still get its share.
List<int> shareOut(int amount, List<int> weights) {
  final total = weights.fold(
    BigInt.zero,
    (sum, weight) => weight > 0 ? sum + BigInt.from(weight) : sum,
  );
  if (amount <= 0 || total == BigInt.zero) {
    return List.filled(weights.length, 0);
  }
  final whole = BigInt.from(amount);
  return [
    for (final weight in weights)
      weight > 0 ? (whole * BigInt.from(weight) ~/ total).toInt() : 0,
  ];
}

/// [part] of [whole] in hundred-thousandths, for comparing shares of a
/// market of billions.
int partsOf(int part, int whole) =>
    whole <= 0 ? 0 : mulDivRound(part, 100000, whole);

/// The sales edge [software]'s sales people give its bids: their power
/// times [SoftwareBusinessDef.salesEdge], at most its `maxSalesEdge`, the
/// best counting in full as a team's do, as its owner takes them to be
/// with [shown].
Fx softwareSalesEdge(
  WorldState world,
  SoftwareDef def,
  SoftwareId software, {
  bool shown = false,
}) {
  final business = def.business;
  if (business == null) return Fx.zero;
  final edge =
      softwarePower(world, def, software, KeyRole.sales, shown: shown) *
      business.salesEdge;
  return edge > business.maxSalesEdge ? business.maxSalesEdge : edge;
}

/// How many tenders [software] may have bids in at once: one a sales
/// person.
int softwareSalesCapacity(WorldState world, SoftwareId software) => [
  for (final person in softwarePeople(world, software))
    if (person.role == KeyRole.sales) person,
].length;

/// The open tenders [software] has bid in.
int softwareBidsOpen(SoftwareMarket market, SoftwareId software) => market
    .tenders
    .where((tender) => tender.isOpen && tender.bidSoftware == software)
    .length;

/// What [software]'s contracts running today bring in a year: its
/// references, for tenders that ask some.
Money softwareReferences(WorldState world, SoftwareId software) {
  var year = Money.zero;
  for (final contract in world.softwareMarket!.contracts) {
    if (contract.software == software && contract.runsOn(world.today)) {
      year += contract.monthly.timesInt(12);
    }
  }
  return year;
}

/// A bid of [price] a seat for software [lead] over its field's standard,
/// on a tender asking [floor], with [edge] of sales edge, as the buyer
/// weighs it: lower is better.
Money weighedBid(
  SoftwareBusinessDef business,
  Money price,
  Fx lead,
  Fx floor,
  Fx edge,
) {
  final over = lead - floor;
  final quality = over > Fx.zero ? expNeg(business.quality * over) : Fx.one;
  return price.times(quality).times(Fx.one - edge);
}

/// Why [software] may not bid for [tender] at [price] as things stand, as
/// a refusal's key; null if it may.
String? softwareBidProblem(
  WorldState world,
  SoftwareDef def,
  Software software,
  SoftwareTender tender,
  Money price,
) {
  if (!tender.isOpen) return 'tenderClosed';
  if (software.field != tender.field) return 'tenderWrongField';
  if (software.status != SoftwareStatus.selling) return 'notSellingYet';
  final market = world.softwareMarket!;
  if (software.level - market.fields[tender.field].standard < tender.floor) {
    return 'belowTenderFloor';
  }
  if (softwareReferences(world, software.id) < tender.references) {
    return 'tenderReferences';
  }
  final bidding = tender.bidSoftware == software.id;
  if (!bidding &&
      softwareBidsOpen(market, software.id) >=
          softwareSalesCapacity(world, software.id)) {
    return 'noSalesCapacity';
  }
  if (price <= Money.zero || price > tender.reference.timesInt(3)) {
    return 'bidPriceRange';
  }
  return null;
}
