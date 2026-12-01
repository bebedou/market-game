import '../content/software_def.dart';
import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/safe_int.dart';
import '../persistence/state_io.dart';
import 'licences.dart';
import 'software_tenders.dart';
import 'startups.dart';

/// The save version from which worlds keep a software market.
const softwareVersion = 35;

/// The months of its record a software product keeps.
const softwareHistoryMonths = 36;

/// The save version from which software may start inside a company that
/// holds other businesses.
const softwareBesideVersion = 42;

/// The save version from which the software market is split into fields,
/// products sell intellectual property their teams build in generations,
/// and software companies go through stages.
const techStagesVersion = 48;

/// Append only.
enum SoftwareStage {
  /// Building its product, or selling less than a scale-up does.
  startUp,

  /// Selling enough to be judged on its sales and growth.
  scaleUp,

  /// In profit and growing at a mature company's pace, or listed: judged
  /// on its profit.
  company,
}

/// Append only.
enum IpStatus {
  /// Its team is building it: it doesn't sell yet.
  building,

  /// What its product sells.
  inUse,

  /// Replaced by a newer generation, or its product closed.
  retired,
}

/// A technology a software company's team builds: one generation of what
/// its product sells, at a level on its field's scale. What the team cost
/// while building it is carried on the company's books as intellectual
/// property, [book], amortised once it is in use.
final class SoftwareIp {
  SoftwareIp({
    required this.generation,
    required this.level,
    required this.started,
    this.status = IpStatus.building,
    this.launchedOn,
    this.book = Money.zero,
  });

  SoftwareIp.read(StateReader reader)
    : generation = reader.readInt(),
      level = Fx.raw(reader.readInt()),
      started = Day(reader.readInt()),
      status = IpStatus.values[reader.readInt()],
      launchedOn = switch (reader.readNullableInt()) {
        final day? => Day(day),
        null => null,
      },
      book = Money(reader.readInt());

  /// First, second and so on.
  final int generation;
  Fx level;

  /// When its team started on it.
  final Day started;
  IpStatus status;

  /// When its product started selling it: its age counts from then.
  Day? launchedOn;

  /// What it stands at in its company's books: its cost, less amortisation.
  Money book;

  void write(StateWriter writer) {
    writer
      ..writeInt(generation)
      ..writeInt(level.raw)
      ..writeInt(started.number)
      ..writeInt(status.index)
      ..writeNullableInt(launchedOn?.number)
      ..writeInt(book.cents);
  }
}

enum SoftwareStatus {
  /// Building its first version: it can't sell yet.
  building,
  selling,

  /// Its owner closed it: its people left and its customers went elsewhere.
  closed,

  /// A rival bought its company.
  sold,
}

/// A month of a software product, for its charts: on the first of the
/// month, as the market turned.
final class SoftwareMonth {
  const SoftwareMonth({
    required this.day,
    required this.customers,
    required this.revenue,
    required this.lead,
    required this.bestRival,
    this.profit = Money.zero,
  });

  SoftwareMonth.read(StateReader reader)
    : day = Day(reader.readInt()),
      customers = reader.readInt(),
      revenue = Money(reader.readInt()),
      lead = Fx.raw(reader.readInt()),
      bestRival = Fx.raw(reader.readInt()),
      profit = reader.version >= softwareBesideVersion
          ? Money(reader.readInt())
          : Money.zero;

  final Day day;
  final int customers;

  /// What its customers pay a month, at its price that day.
  final Money revenue;

  /// How far it stood over the market's standard, and the best rival.
  final Fx lead;
  final Fx bestRival;

  /// What a month left it after its costs that day; zero in a save from
  /// before software could sit beside other businesses.
  final Money profit;

  void write(StateWriter writer) {
    writer
      ..writeInt(day.number)
      ..writeInt(customers)
      ..writeInt(revenue.cents)
      ..writeInt(lead.raw)
      ..writeInt(bestRival.raw)
      ..writeInt(profit.cents);
  }
}

/// A funding round: investors put [money] in for [share] of the company,
/// which was worth [value] before it. [series] is its place among the
/// rounds a company may raise: the seed round, then Series A, B and so on.
final class FundingRound {
  const FundingRound({
    required this.day,
    required this.money,
    required this.share,
    required this.value,
    required this.series,
  });

  FundingRound.read(StateReader reader, {required int position})
    : day = Day(reader.readInt()),
      money = Money(reader.readInt()),
      share = Fx.raw(reader.readInt()),
      value = Money(reader.readInt()),
      series = reader.version >= techStagesVersion
          ? reader.readInt()
          : position;

  final Day day;
  final Money money;
  final Fx share;
  final Money value;
  final int series;

  void write(StateWriter writer) {
    writer
      ..writeInt(day.number)
      ..writeInt(money.cents)
      ..writeInt(share.raw)
      ..writeInt(value.cents)
      ..writeInt(series);
  }
}

/// A rival's offer to buy a software company whole, for [price], until
/// [expires].
final class SoftwareOffer {
  const SoftwareOffer({
    required this.rival,
    required this.price,
    required this.expires,
  });

  SoftwareOffer.read(StateReader reader)
    : rival = SoftwareRivalId(reader.readInt()),
      price = Money(reader.readInt()),
      expires = Day(reader.readInt());

  final SoftwareRivalId rival;
  final Money price;
  final Day expires;

  void write(StateWriter writer) {
    writer
      ..writeInt(rival.index)
      ..writeInt(price.cents)
      ..writeInt(expires.number);
  }
}

/// A software company's product: a business unit of its own company, which
/// holds nothing else. Its people build the intellectual property it sells,
/// in generations, and its customers pay [price] a month each.
final class Software {
  Software({
    required this.id,
    required this.company,
    required this.country,
    required this.name,
    required this.founded,
    required Fx level,
    required this.price,
    this.field = 0,
  }) : status = SoftwareStatus.building,
       customers = 0,
       marketing = Money.zero,
       investors = Fx.zero,
       rounds = [],
       history = [],
       ips = [SoftwareIp(generation: 1, level: level, started: founded)],
       effort = Fx.zero,
       stage = SoftwareStage.startUp,
       stageSince = founded;

  Software.read(this.id, StateReader reader)
    : company = CompanyId(reader.readInt()),
      country = CountryId(reader.readInt()),
      name = reader.readString(),
      founded = Day(reader.readInt()),
      status = SoftwareStatus.values[reader.readInt()],
      ips = [],
      customers = 0,
      price = Money.zero,
      marketing = Money.zero,
      investors = Fx.zero,
      rounds = [],
      history = [],
      field = 0,
      effort = Fx.zero,
      stage = SoftwareStage.startUp,
      stageSince = Day(0) {
    final level = Fx.raw(reader.readInt());
    customers = reader.readInt();
    price = Money(reader.readInt());
    marketing = Money(reader.readInt());
    launchedOn = switch (reader.readNullableInt()) {
      final day? => Day(day),
      null => null,
    };
    investors = Fx.raw(reader.readInt());
    for (var i = 0, n = reader.readInt(); i < n; i++) {
      rounds.add(FundingRound.read(reader, position: i));
    }
    offer = reader.readBool() ? SoftwareOffer.read(reader) : null;
    for (var i = 0, n = reader.readInt(); i < n; i++) {
      history.add(SoftwareMonth.read(reader));
    }
    if (reader.version >= techStagesVersion) {
      field = reader.readInt();
      for (var i = 0, n = reader.readInt(); i < n; i++) {
        ips.add(SoftwareIp.read(reader));
      }
      effort = Fx.raw(reader.readInt());
      stage = SoftwareStage.values[reader.readInt()];
      stageSince = Day(reader.readInt());
    } else {
      // Its product as one IP, first of its line, its cost long expensed;
      // its stage is set from its numbers once the world is read.
      ips.add(
        SoftwareIp(
          generation: 1,
          level: level,
          started: founded,
          status: switch (status) {
            SoftwareStatus.building => IpStatus.building,
            SoftwareStatus.selling => IpStatus.inUse,
            _ => IpStatus.retired,
          },
          launchedOn: launchedOn,
        ),
      );
      stageSince = founded;
    }
  }

  final SoftwareId id;

  /// Its company, until the owner moves it to another.
  CompanyId company;

  /// Where it works from: its people are paid at that country's wages and
  /// it pays tax there.
  final CountryId country;
  String name;
  final Day founded;
  SoftwareStatus status;

  /// Its place in `SoftwareDef.fields`: the market it sells in.
  int field;

  /// Its intellectual property, oldest first: the generation in use, any
  /// being built, and those retired.
  final List<SoftwareIp> ips;

  /// The share of its team's work going to a next generation while one is
  /// being built beside the one in use.
  Fx effort;

  /// Its stage, and the day it reached it.
  SoftwareStage stage;
  Day stageSince;
  int customers;

  /// What a customer pays a month.
  Money price;

  /// What it spends on marketing a month.
  Money marketing;

  /// When its first version went on sale.
  Day? launchedOn;

  /// The share of its company outside investors hold; its owner holds the
  /// rest.
  Fx investors;
  final List<FundingRound> rounds;

  /// A rival's standing offer to buy it, if any.
  SoftwareOffer? offer;

  /// Its months, oldest first, at most [softwareHistoryMonths].
  final List<SoftwareMonth> history;

  /// The IP its product sells, or, before its first version sells, the one
  /// being built.
  SoftwareIp get current {
    for (var i = ips.length - 1; i >= 0; i--) {
      if (ips[i].status == IpStatus.inUse) return ips[i];
    }
    for (final ip in ips) {
      if (ip.status == IpStatus.building) return ip;
    }
    return ips.last;
  }

  /// A next generation being built beside the one in use, if any.
  SoftwareIp? get next {
    if (status != SoftwareStatus.selling) return null;
    for (final ip in ips) {
      if (ip.status == IpStatus.building) return ip;
    }
    return null;
  }

  /// How good its product is, on its field's scale: against the standard,
  /// its lead.
  Fx get level => current.level;
  set level(Fx value) => current.level = value;

  /// What its IP stands at in its company's books.
  Money get ipBook => ips.fold(Money.zero, (sum, ip) => sum + ip.book);

  /// Whether it is still its company's to run: building or selling.
  bool get running =>
      status == SoftwareStatus.building || status == SoftwareStatus.selling;

  /// The share of its company its owner holds.
  Fx get stake => Fx.one - investors;

  void record(SoftwareMonth month) {
    history.add(month);
    if (history.length > softwareHistoryMonths) history.removeAt(0);
  }

  void write(StateWriter writer) {
    writer
      ..writeInt(company.index)
      ..writeInt(country.index)
      ..writeString(name)
      ..writeInt(founded.number)
      ..writeInt(status.index)
      ..writeInt(level.raw)
      ..writeInt(customers)
      ..writeInt(price.cents)
      ..writeInt(marketing.cents)
      ..writeNullableInt(launchedOn?.number)
      ..writeInt(investors.raw)
      ..writeInt(rounds.length);
    for (final round in rounds) {
      round.write(writer);
    }
    writer.writeBool(offer != null);
    offer?.write(writer);
    writer.writeInt(history.length);
    for (final month in history) {
      month.write(writer);
    }
    writer
      ..writeInt(field)
      ..writeInt(ips.length);
    for (final ip in ips) {
      ip.write(writer);
    }
    writer
      ..writeInt(effort.raw)
      ..writeInt(stage.index)
      ..writeInt(stageSince.number);
  }
}

/// Append only.
enum RivalStatus { building, selling, folded }

/// A rival in the software market, run by formula: one of those there at
/// the start, a company that started up since, or everyone else in a
/// field, as one.
final class SoftwareRival {
  SoftwareRival({
    required this.id,
    required this.name,
    required this.founded,
    required this.status,
    required this.level,
    required this.customers,
    required this.price,
    required this.marketingShare,
    required this.marketingBudget,
    required this.pace,
    required this.basePace,
    required this.appeal,
    this.field = 0,
    this.rest = false,
    this.startup = false,
    this.launchedOn,
    Day? ipSince,
    this.renewsOn,
    this.generation = 1,
    this.discount = Fx.zero,
    this.venture,
  }) : customersBefore = customers,
       ipSince = ipSince ?? founded;

  SoftwareRival.read(this.id, StateReader reader)
    : name = reader.readString(),
      founded = Day(reader.readInt()),
      status = RivalStatus.values[reader.readInt()],
      level = Fx.raw(reader.readInt()),
      customers = reader.readInt(),
      customersBefore = reader.readInt(),
      price = Fx.raw(reader.readInt()),
      marketingShare = Fx.raw(reader.readInt()),
      marketingBudget = Money(reader.readInt()),
      pace = Fx.raw(reader.readInt()),
      basePace = Fx.raw(reader.readInt()),
      appeal = Fx.raw(reader.readInt()),
      rest = reader.readBool(),
      launchedOn = switch (reader.readNullableInt()) {
        final day? => Day(day),
        null => null,
      },
      field = 0,
      startup = false,
      ipSince = Day(0),
      generation = 1,
      discount = Fx.zero {
    ipSince = founded;
    if (reader.version < techStagesVersion) return;
    field = reader.readInt();
    startup = reader.readBool();
    ipSince = Day(reader.readInt());
    renewsOn = switch (reader.readNullableInt()) {
      final day? => Day(day),
      null => null,
    };
    generation = reader.readInt();
    if (reader.version < softwareTendersVersion) return;
    discount = Fx.raw(reader.readInt());
    if (reader.version < startupsVersion) return;
    appeal = Fx.raw(reader.readInt());
    marketingBudget = Money(reader.readInt());
    if (reader.readBool()) venture = Venture.read(reader);
  }

  final SoftwareRivalId id;
  final String name;
  final Day founded;
  RivalStatus status;
  Fx level;
  int customers;

  /// Its customers a month before, to tell whether it is losing them.
  int customersBefore;

  /// Its price against its field's.
  final Fx price;

  /// What it spends on marketing a month: a share of its revenue, and a
  /// budget on top.
  final Fx marketingShare;
  Money marketingBudget;

  /// What its people build a month with no lead on a new IP, as level, now
  /// and as it tends to.
  Fx pace;
  Fx basePace;

  /// What its design adds, as lead.
  Fx appeal;

  /// Its place in `SoftwareDef.fields`.
  int field;

  /// Whether it stands for everyone else in its field.
  final bool rest;

  /// Whether it started up during the game.
  bool startup;
  Day? launchedOn;

  /// When the IP it sells was started, when it launches its next
  /// generation (null for everyone else, who doesn't age), and which
  /// generation it sells.
  Day ipSince;
  Day? renewsOn;
  int generation;

  /// In a business field, how far under its usual price it bids: deeper
  /// after losing a tender to the player, easing after winning one.
  Fx discount;

  /// A start-up's team, cash and owners, if it was founded with them.
  Venture? venture;

  bool get selling => status == RivalStatus.selling;

  void write(StateWriter writer) {
    writer
      ..writeString(name)
      ..writeInt(founded.number)
      ..writeInt(status.index)
      ..writeInt(level.raw)
      ..writeInt(customers)
      ..writeInt(customersBefore)
      ..writeInt(price.raw)
      ..writeInt(marketingShare.raw)
      ..writeInt(marketingBudget.cents)
      ..writeInt(pace.raw)
      ..writeInt(basePace.raw)
      ..writeInt(appeal.raw)
      ..writeBool(rest)
      ..writeNullableInt(launchedOn?.number)
      ..writeInt(field)
      ..writeBool(startup)
      ..writeInt(ipSince.number)
      ..writeNullableInt(renewsOn?.number)
      ..writeInt(generation)
      ..writeInt(discount.raw)
      ..writeInt(appeal.raw)
      ..writeInt(marketingBudget.cents)
      ..writeBool(venture != null);
    venture?.write(writer);
  }
}

/// One field of the software market: its standard and its customers.
final class SoftwareField {
  SoftwareField({required this.standard, required this.customers})
    : customersBefore = customers;

  SoftwareField.read(StateReader reader)
    : standard = Fx.raw(reader.readInt()),
      customers = reader.readInt(),
      customersBefore = reader.readInt() {
    if (reader.version >= softwareTendersVersion) {
      budget = Money(reader.readInt());
    }
  }

  /// Where its standard stands: what its products' leads are measured
  /// against.
  Fx standard;

  /// Everyone who pays for its software, its products' customers together.
  int customers;

  /// [customers] before the month's turn, to tell a rival's share then.
  int customersBefore;

  /// For a field of business software, what its buyers spend on it a year,
  /// as of the first of the month.
  Money budget = Money.zero;

  void write(StateWriter writer) {
    writer
      ..writeInt(standard.raw)
      ..writeInt(customers)
      ..writeInt(customersBefore)
      ..writeInt(budget.cents);
  }
}

/// The world market for software, in fields: each one's standard and
/// customers, and the rivals run by formula. The players' products are in
/// `WorldState.software`.
final class SoftwareMarket {
  SoftwareMarket({required this.fields, required this.rivals})
    : tenders = [],
      contracts = [],
      licences = [];

  SoftwareMarket.read(StateReader reader)
    : fields = [],
      rivals = [],
      tenders = [],
      contracts = [],
      licences = [] {
    if (reader.version >= techStagesVersion) {
      for (var i = 0, n = reader.readInt(); i < n; i++) {
        fields.add(SoftwareField.read(reader));
      }
    } else {
      // One market, split into fields once the world is read.
      fields.add(
        SoftwareField(standard: Fx.raw(reader.readInt()), customers: 0)
          ..customers = reader.readInt()
          ..customersBefore = reader.readInt(),
      );
    }
    for (var i = 0, n = reader.readInt(); i < n; i++) {
      rivals.add(SoftwareRival.read(SoftwareRivalId(i), reader));
    }
    if (reader.version < softwareTendersVersion) return;
    tenders.addAll([
      for (var i = 0, n = reader.readInt(); i < n; i++)
        SoftwareTender.read(reader),
    ]);
    contracts.addAll([
      for (var i = 0, n = reader.readInt(); i < n; i++)
        SoftwareContract.read(reader),
    ]);
    tendered = reader.readInt();
    if (reader.version < startupsVersion) return;
    licences.addAll([
      for (var i = 0, n = reader.readInt(); i < n; i++)
        SoftwareLicence.read(reader),
    ]);
  }

  /// Its fields, by their place in `SoftwareDef.fields`.
  final List<SoftwareField> fields;

  /// Every rival there ever was, by [SoftwareRivalId]; those folded stay.
  final List<SoftwareRival> rivals;

  /// Companies' tenders for business software, open and closed within the
  /// months kept, and their contracts with the players' software, running
  /// and ended within them.
  final List<SoftwareTender> tenders;
  final List<SoftwareContract> contracts;

  /// How many tenders were ever opened: the next one's number.
  int tendered = 0;

  /// Licences of IP between the players' software and rivals, asked for,
  /// running and past, by their number.
  final List<SoftwareLicence> licences;

  /// Everyone who pays for software, in every field.
  int get customers => fields.fold(0, (sum, field) => sum + field.customers);

  /// Everyone else in [field], as one rival.
  SoftwareRival restOf(int field) =>
      rivals.firstWhere((rival) => rival.rest && rival.field == field);

  void write(StateWriter writer) {
    writer.writeInt(fields.length);
    for (final field in fields) {
      field.write(writer);
    }
    writer.writeInt(rivals.length);
    for (final rival in rivals) {
      rival.write(writer);
    }
    writer.writeInt(tenders.length);
    for (final tender in tenders) {
      tender.write(writer);
    }
    writer.writeInt(contracts.length);
    for (final contract in contracts) {
      contract.write(writer);
    }
    writer
      ..writeInt(tendered)
      ..writeInt(licences.length);
    for (final licence in licences) {
      licence.write(writer);
    }
  }
}

/// The software market as [def] sets it out on [day]: each field at the
/// standard and its share of the customers, each rival at its share and
/// its lead, its pace what keeps that lead on a new IP, its IP as old as
/// [def] says and its next generation due as its field's IPs age.
SoftwareMarket initialSoftwareMarket(SoftwareDef def, Day day) {
  final fields = [
    for (final field in def.fields)
      SoftwareField(
        standard: def.standard,
        customers: mulDivRound(def.customers, field.share.raw, Fx.scale),
      ),
  ];
  final placed = List.filled(fields.length, 0);
  final rivals = <SoftwareRival>[];
  for (final (i, rival) in def.rivals.indexed) {
    final made = rivalFromDef(def, i, SoftwareRivalId(i), day, def.standard);
    placed[rival.field] += made.customers;
    rivals.add(made);
  }
  // Everyone else in a field holds what the named rivals there don't.
  for (final rival in rivals) {
    if (!rival.rest) continue;
    rival
      ..customers = fields[rival.field].customers - placed[rival.field]
      ..customersBefore = rival.customers;
  }
  return SoftwareMarket(fields: fields, rivals: rivals);
}

/// Rival [index] of [def]'s as it is at the start, given [id], on [day],
/// its field's standard [standard]: at its share of the world's customers
/// (none in a business field, or for everyone else, which takes what the
/// others leave), its lead, a pace that holds it over a generation's life
/// on average, its IP as old as [def] says.
SoftwareRival rivalFromDef(
  SoftwareDef def,
  int index,
  SoftwareRivalId id,
  Day day,
  Fx standard,
) {
  final rival = def.rivals[index];
  final field = rival.field;
  final customers = rival.rest || def.fields[field].business
      ? 0
      : mulDivRound(def.customers, rival.share.raw, Fx.scale);
  // What holds its lead over a generation's life, on average: harder
  // than a new IP, easier than an old one. Everyone else never ages.
  final pace =
      steadyPace(def, field, rival.lead) *
      (rival.rest ? Fx.one : midLife(def, field));
  final since = Day(day.number - rival.age * 365);
  return SoftwareRival(
    id: id,
    name: rival.name,
    founded: day,
    status: RivalStatus.selling,
    level: standard + rival.lead,
    customers: customers,
    price: rival.price,
    marketingShare: rival.marketing,
    marketingBudget: Money.zero,
    pace: pace,
    basePace: pace,
    appeal: Fx.zero,
    field: field,
    rest: rival.rest,
    launchedOn: day,
    ipSince: since,
    renewsOn: rival.rest
        ? null
        : renewalDay(def, field, since, Fx.raw(index * 3700 % Fx.scale)),
  );
}

/// The day a rival whose IP was started [since] launches its next
/// generation, in [field]: when that field's IPs have aged their
/// [SoftwareFieldDef.ageing] years, early or late by up to
/// [SoftwareDef.renewalSpread] of it, as [draw] (from 0 to 1) falls.
Day renewalDay(SoftwareDef def, int field, Day since, Fx draw) {
  final years = def.fields[field].ageing;
  final spread = def.renewalSpread * (draw.timesInt(2) - Fx.one);
  final days = (Fx.fromInt(years * 365) * (Fx.one + spread)).roundToInt();
  return Day(since.number + (days > 30 ? days : 30));
}

/// How much harder [def]'s IPs in [field] are to build on at [age] days:
/// one, and one more for each [SoftwareFieldDef.ageing] years.
Fx ageFactor(SoftwareDef def, int field, int age) {
  if (age <= 0) return Fx.one;
  final years = def.fields[field].ageing * 365;
  return Fx.one + Fx.raw(mulDivRound(age, Fx.scale, years));
}

/// How much harder an IP in [field] is to build on halfway through the
/// life its field's ageing gives it: what a rival paces itself by.
Fx midLife(SoftwareDef def, int field) =>
    ageFactor(def, field, def.fields[field].ageing * 365 ~/ 2);

/// How far [field]'s standard rises a month.
Fx fieldRise(SoftwareDef def, int field) => def.rise * def.fields[field].rise;

/// The pace that holds a product [lead] ahead of [field]'s standard on a
/// new IP.
Fx steadyPace(SoftwareDef def, int field, Fx lead) =>
    fieldRise(def, field) *
    (Fx.one + def.hardness * (lead > Fx.zero ? lead : Fx.zero));
