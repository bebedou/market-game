import '../content/content_db.dart';
import '../content/software_def.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import 'software.dart';
import 'software_rules.dart';
import 'startups.dart';
import 'talent.dart';
import 'world_state.dart';

/// The people working for start-up [rival], in the order hired.
List<KeyPerson> venturePeople(WorldState world, SoftwareRivalId rival) => [
  for (final person in world.keyPeople)
    if (person.status == KeyStatus.employed && person.rival == rival) person,
];

/// What [people] build with, as [softwareBuildPower] has it: at their true
/// levels or, with [shown], as an employer or an investor takes them.
Fx peopleBuildPower(
  SoftwareDef def,
  List<KeyPerson> people, {
  bool shown = false,
}) => teamPower([
  for (final person in people)
    if (person.role != KeyRole.sales)
      def
              .levels[shown
                  ? person.shownLevel(def.revealMonths)
                  : person.level]
              .power *
          (person.role == KeyRole.designer ? def.designerBuild : Fx.one),
], def.decay);

/// What [people]'s designers add up to, at their true levels.
Fx peopleDesignPower(SoftwareDef def, List<KeyPerson> people) => teamPower([
  for (final person in people)
    if (person.role == KeyRole.designer) def.levels[person.level].power,
], def.decay);

/// What [people] cost a month in [country], at software pay.
Money peoplePayroll(
  WorldState world,
  ContentDb content,
  SoftwareDef def,
  CountryId country,
  List<KeyPerson> people,
) {
  final level = softwareWageLevel(world, content, country);
  return people.fold(
    Money.zero,
    (sum, person) => sum + softwareSalary(def, person, level),
  );
}

/// What an office for [people] people costs a month in [country].
Money peopleOffice(
  WorldState world,
  SoftwareDef def,
  CountryId country,
  int people,
) => def.office.timesInt(people).times(world.macroOf(country).priceIndex);

/// What start-up [rival] costs a month as things stand: its team, its
/// office, serving its customers and, once it sells, its marketing.
Money ventureCosts(
  WorldState world,
  ContentDb content,
  SoftwareDef def,
  SoftwareRival rival,
) {
  final venture = rival.venture!;
  final people = venturePeople(world, rival.id);
  final revenue = rivalMonthRevenue(world, def, rival);
  final business = def.fields[rival.field].business;
  final serving = business && def.business != null
      ? def.business!.serving
      : def.serving;
  return peoplePayroll(world, content, def, venture.country, people) +
      peopleOffice(world, def, venture.country, people.length) +
      revenue.times(serving) +
      (rival.selling && !business ? venture.marketing : Money.zero);
}

/// The seats or customers start-up [rival] serves: its customers, or in a
/// business field its contracts' seats.
int ventureCustomers(WorldState world, SoftwareDef def, SoftwareRival rival) {
  if (!def.fields[rival.field].business) return rival.customers;
  var seats = 0;
  for (final contract in world.softwareMarket!.contracts) {
    if (contract.rival == rival.id && contract.runsOn(world.today)) {
      seats += contract.current;
    }
  }
  return seats;
}

/// What start-up [rival] is worth, as investors value a software company
/// at its stage (see [worthByStage]): its team as its record shows it,
/// its IP at cost, its revenue, plus its cash.
SoftwareWorth ventureWorth(
  WorldState world,
  ContentDb content,
  SoftwareDef def,
  SoftwareRival rival,
) {
  final venture = rival.venture!;
  final people = venturePeople(world, rival.id);
  final field = rival.field;
  final running = venture.end == null;
  final worth = worthByStage(
    world,
    content,
    def,
    field: field,
    stage: venture.stage,
    stageSince: venture.stageSince,
    yearRevenue: rivalMonthRevenue(world, def, rival).timesInt(12),
    growth: historyGrowth(venture.history, ventureCustomers(world, def, rival)),
    power: peopleBuildPower(def, people, shown: true),
    lead: rival.level - world.softwareMarket!.fields[field].standard,
    age: rival.selling
        ? ageFactor(def, field, world.today.number - rival.ipSince.number)
        : Fx.one,
    payroll: running
        ? peoplePayroll(world, content, def, venture.country, people)
        : Money.zero,
    ip: venture.ipBook,
    yearProfit: historyYearProfit(venture.history),
    others: venture.cash,
  );
  if (venture.stage != SoftwareStage.startUp) return worth;
  // Investors pay for the chance a team that outpaces the market becomes
  // far more; its IP at cost is what it is.
  final premium = def.ventures?.earlyPremium ?? Fx.one;
  final team = worth.team.times(premium);
  final early = team + worth.ip;
  final sales = worth.yearRevenue.times(worth.multiple);
  var business = sales > early ? sales : early;
  final floor = (def.ventures?.valuationFloor ?? Money.zero).times(
    world.macro.priceIndex,
  );
  if (business < floor) business = floor;
  final total = business + venture.cash;
  return (
    worth: total > Money.zero ? total : Money.zero,
    business: business,
    yearRevenue: worth.yearRevenue,
    growth: worth.growth,
    multiple: worth.multiple,
    team: team,
    ip: worth.ip,
    yearProfit: worth.yearProfit,
    profitMultiple: worth.profitMultiple,
  );
}

/// What a start-up's holders accept for all of it: its worth at the
/// scenario's premium.
Money ventureAsking(
  WorldState world,
  ContentDb content,
  SoftwareDef def,
  SoftwareRival rival,
) => ventureWorth(
  world,
  content,
  def,
  rival,
).worth.times(def.ventures?.buyPremium ?? Fx.one);

/// What [stake] of a start-up whose latest round valued it at [value]
/// after the money is worth on paper.
Money stakeOnPaper(Fx share, Money value) => value.times(share);

/// What start-up [venture] was valued at after its latest round: what the
/// round's investors paid for their share; nothing before any round.
Money lastRoundValue(Venture venture) {
  final last = venture.rounds.lastOrNull;
  if (last == null) return Money.zero;
  return last.value + last.money;
}

/// What [owner]'s stake in start-up [rival] is worth on paper: its share
/// of what the latest round valued it at, or, before any, of its worth.
Money ventureStakeWorth(
  WorldState world,
  ContentDb content,
  SoftwareDef def,
  SoftwareRival rival,
  VentureStake stake,
) {
  final venture = rival.venture!;
  if (venture.end != null || !stake.held) return Money.zero;
  final value = venture.rounds.isEmpty
      ? ventureWorth(world, content, def, rival).worth
      : lastRoundValue(venture);
  return stakeOnPaper(stake.share, value);
}

/// What [owner]'s stakes in start-ups are worth on paper, together.
Money venturesWorth(WorldState world, ContentDb content, int owner) {
  final def = content.software;
  final market = world.softwareMarket;
  if (def == null || market == null) return Money.zero;
  var worth = Money.zero;
  for (final rival in market.rivals) {
    final venture = rival.venture;
    if (venture == null || venture.end != null) continue;
    for (final stake in venture.stakes) {
      if (stake.held && stake.owner == owner) {
        worth += ventureStakeWorth(world, content, def, rival, stake);
      }
    }
  }
  return worth;
}

/// Whether [owner] holds a stake in a start-up still running, or has money
/// in a round still open.
bool holdsStakes(WorldState world, int owner) {
  for (final rival in world.softwareMarket?.rivals ?? const <SoftwareRival>[]) {
    final venture = rival.venture;
    if (venture == null || venture.end != null) continue;
    if (venture.stakeOf(owner) != null) return true;
    if (venture.round?.pledged.any((p) => p.owner == owner) ?? false) {
      return true;
    }
  }
  return false;
}

/// The named rival leading [field]: of those there at the start and
/// selling, the one with most customers, then the furthest ahead; null if
/// none is.
SoftwareRival? fieldLeader(SoftwareMarket market, int field) {
  SoftwareRival? best;
  for (final rival in market.rivals) {
    if (!rival.selling || rival.rest || rival.startup || rival.field != field) {
      continue;
    }
    if (best == null ||
        rival.customers > best.customers ||
        (rival.customers == best.customers && rival.level > best.level)) {
      best = rival;
    }
  }
  return best;
}

/// Whether start-up [rival] is one the player may still invest in or buy.
bool ventureOpen(SoftwareRival rival) =>
    rival.venture != null &&
    rival.venture!.end == null &&
    rival.status != RivalStatus.folded;

/// The months a start-up's cash lasts at [costs] a month less [revenue];
/// null if it isn't losing money.
int? ventureRunway(Money cash, Money costs, Money revenue) =>
    runwayMonths(cash, costs - revenue);
