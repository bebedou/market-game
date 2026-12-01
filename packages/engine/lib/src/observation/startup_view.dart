import '../content/content_db.dart';
import '../content/software_def.dart';
import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../state/licences.dart';
import '../state/software.dart';
import '../state/software_rules.dart';
import '../state/startup_rules.dart';
import '../state/startups.dart';
import '../state/world_state.dart';
import '../systems/licences.dart' show licenceRoyalty;
import 'observation.dart' show KeyPersonView;

/// A start-up's open round, as anyone sees it.
typedef StartupRoundView = ({
  /// 0 the seed round, 1 Series A and so on.
  int series,

  /// The share of it the round sells, what it raises, and what it values
  /// the start-up at before the money.
  Fx share,
  Money money,
  Money value,

  /// What is left to take, and what the player's holders have put in.
  Money left,
  Money yours,
  Day closes,
});

/// A stake of the player's in a start-up.
typedef StartupStakeView = ({
  /// Who holds it: see `holdingOwner`.
  int owner,
  Fx share,
  Money cost,

  /// What it is worth on paper; once ended, what it came to.
  Money worth,
  bool held,
});

/// A start-up as anyone may see it, with the player's stakes in it.
typedef StartupView = ({
  SoftwareRivalId id,
  String name,
  int field,
  CountryId country,
  Day founded,
  RivalStatus status,
  SoftwareStage stage,

  /// How it ended, if it has: when, sold to whom (null bought by the
  /// player) and for how much.
  VentureEnd? end,
  Day? ended,
  String? buyer,
  Money? price,

  /// Its people, at their repute until they have worked long enough to
  /// show their level.
  List<KeyPersonView> team,

  /// How far its product stands over its field's standard; what it built
  /// a month over the last months it has (its lead's change plus the
  /// standard's rise); and what a team reputed as its people are would
  /// build.
  Fx lead,
  Fx built,
  Fx reputed,
  Fx rise,
  int customers,

  /// What it bills and costs a month, its cash, and the months its cash
  /// lasts at that loss (null if it isn't losing money).
  Money revenue,
  Money costs,
  Money cash,
  int? runway,

  /// What it is worth, what its holders accept for it, and what its
  /// latest round valued it at after the money (zero before any).
  SoftwareWorth worth,
  Money asking,
  Money lastValue,
  List<FundingRound> rounds,
  StartupRoundView? round,

  /// The share its founders hold, and the player's.
  Fx founders,
  Fx yours,
  List<StartupStakeView> stakes,
  List<SoftwareMonth> history,
});

/// A licence of a player's software's IP, as its owner sees it.
typedef LicenceView = ({
  int number,

  /// Licensed out to a rival, or in from one.
  bool outward,
  int generation,
  SoftwareRivalId rival,
  String rivalName,

  /// The share of the licensee's revenue it pays a month, and about what
  /// that comes to now; for a retired IP offered for, what the rival pays
  /// to buy it outright.
  Fx royalty,
  Money monthly,
  Money price,

  /// Whether the IP is retired.
  bool retired,

  /// How far over the standard the licensee stands, and would stand.
  Fx leadNow,
  Fx leadAfter,
  LicenceStatus status,
  Day offered,
  Day expires,
  Day? starts,
  Day? ends,
  Money paid,
});

/// A named rival's previous generation, as a player's software building
/// an IP may license it.
typedef LicensableView = ({
  SoftwareRivalId rival,
  String name,

  /// Where its IP would put the one being built, against the standard,
  /// and the royalty it asks.
  Fx leadAfter,
  Fx royalty,
});

/// What [rival]'s team built a month over its last [months] months on
/// record: its lead's change, plus the standard's rise.
Fx builtPerMonth(SoftwareDef def, SoftwareRival rival, {int months = 6}) {
  final history = rival.venture?.history ?? const <SoftwareMonth>[];
  if (history.length < 2) return Fx.zero;
  final from = history.length - 1 - months < 0
      ? 0
      : history.length - 1 - months;
  final span = history.length - 1 - from;
  final change = history.last.lead - history[from].lead;
  return Fx.raw(change.raw ~/ span) + fieldRise(def, rival.field);
}

/// Every start-up still running, and those that ended in which the player
/// held a stake, newest first.
List<StartupView> startupViews(WorldState world, ContentDb content) {
  final def = content.software;
  final market = world.softwareMarket;
  if (def == null || market == null || def.ventures == null) return const [];
  return List.unmodifiable([
    for (final rival in market.rivals.reversed)
      if (rival.venture case final venture?
          when venture.end == null || venture.stakes.isNotEmpty)
        startupView(world, content, rival),
  ]);
}

/// Start-up [rival] as anyone sees it.
StartupView startupView(
  WorldState world,
  ContentDb content,
  SoftwareRival rival,
) {
  final def = content.software!;
  final market = world.softwareMarket!;
  final venture = rival.venture!;
  final people = venturePeople(world, rival.id);
  final field = market.fields[rival.field];
  final level = softwareWageLevel(world, content, venture.country);
  final open = venture.end == null;
  final revenue = open ? rivalMonthRevenue(world, def, rival) : Money.zero;
  final costs = open ? ventureCosts(world, content, def, rival) : Money.zero;
  final lead = rival.level - field.standard;
  final reputed = softwareProgress(
    def,
    peopleBuildPower(def, people, shown: true),
    lead,
    age: rival.selling
        ? ageFactor(def, rival.field, world.today.number - rival.ipSince.number)
        : Fx.one,
  );
  final worth = ventureWorth(world, content, def, rival);
  final round = venture.round;
  final last = lastRoundValue(venture);
  return (
    id: rival.id,
    name: rival.name,
    field: rival.field,
    country: venture.country,
    founded: rival.founded,
    status: rival.status,
    stage: venture.stage,
    end: venture.end,
    ended: venture.ended,
    buyer: switch (venture.buyer) {
      final id? => market.rivals[id.index].name,
      null => null,
    },
    price: venture.price,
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
    lead: lead,
    built: builtPerMonth(def, rival),
    reputed: reputed,
    rise: fieldRise(def, rival.field),
    customers: ventureCustomers(world, def, rival),
    revenue: revenue,
    costs: costs,
    cash: venture.cash,
    runway: open ? ventureRunway(venture.cash, costs, revenue) : null,
    worth: worth,
    asking: open ? worth.worth.times(def.ventures!.buyPremium) : Money.zero,
    lastValue: last,
    rounds: List.unmodifiable(venture.rounds),
    round: round == null
        ? null
        : (
            series: round.series,
            share: round.share,
            money: round.money,
            value: round.value,
            left: round.left,
            yours: round.taken,
            closes: round.closes,
          ),
    founders: Fx.one - venture.investors,
    yours: venture.playerShare,
    stakes: List.unmodifiable([
      for (final stake in venture.stakes)
        (
          owner: stake.owner,
          share: stake.share,
          cost: stake.cost,
          worth:
              stake.proceeds ??
              ventureStakeWorth(world, content, def, rival, stake),
          held: stake.held,
        ),
    ]),
    history: List.unmodifiable(venture.history),
  );
}

/// [software]'s licences, newest first, as its owner sees them.
List<LicenceView> licenceViews(
  WorldState world,
  ContentDb content,
  Software software,
) {
  final def = content.software!;
  final market = world.softwareMarket!;
  final standard = market.fields[software.field].standard;
  return List.unmodifiable([
    for (final licence in market.licences.reversed)
      if (licence.software == software.id)
        _licenceView(world, def, market, software, licence, standard),
  ]);
}

LicenceView _licenceView(
  WorldState world,
  SoftwareDef def,
  SoftwareMarket market,
  Software software,
  SoftwareLicence licence,
  Fx standard,
) {
  final rival = market.rivals[licence.rival.index];
  final ip = software.ips
      .where((ip) => ip.generation == licence.generation)
      .firstOrNull;
  final monthly = !licence.running
      ? Money.zero
      : licence.outward
      ? rivalMonthRevenue(world, def, rival).times(licence.royalty)
      : softwareRevenue(world, def, software).times(licence.royalty);
  return (
    number: licence.number,
    outward: licence.outward,
    generation: licence.generation,
    rival: licence.rival,
    rivalName: rival.name,
    royalty: licence.royalty,
    monthly: licence.status == LicenceStatus.offered
        ? rivalMonthRevenue(world, def, rival).times(licence.royalty)
        : monthly,
    price: licence.price,
    retired: licence.outward && ip?.status == IpStatus.retired,
    leadNow: rival.level - standard,
    leadAfter: licence.level - standard,
    status: licence.status,
    offered: licence.offered,
    expires: licence.expires,
    starts: licence.starts,
    ends: licence.ends,
    paid: licence.paid,
  );
}

/// The named rivals whose previous generation [software]'s IP being built
/// may license, and where that would put it; none while a licence in runs
/// or nothing is being built.
List<LicensableView> licensableViews(
  WorldState world,
  ContentDb content,
  Software software,
) {
  final def = content.software!;
  final licensing = def.licensing;
  final market = world.softwareMarket!;
  if (licensing == null) return const [];
  final building = switch (software.status) {
    SoftwareStatus.building => software.current,
    SoftwareStatus.selling => software.next,
    _ => null,
  };
  if (building == null ||
      market.licences.any(
        (licence) =>
            !licence.outward &&
            licence.running &&
            licence.software == software.id,
      )) {
    return const [];
  }
  final standard = market.fields[software.field].standard;
  return List.unmodifiable([
    for (final rival in market.rivals)
      if (!rival.rest &&
          !rival.startup &&
          rival.selling &&
          rival.field == software.field &&
          rival.level - def.renewalStep - licensing.inGap > building.level)
        (
          rival: rival.id,
          name: rival.name,
          leadAfter: rival.level - def.renewalStep - licensing.inGap - standard,
          royalty: licenceRoyalty(
            licensing,
            rival.level - def.renewalStep - licensing.inGap - building.level,
          ),
        ),
  ]);
}
