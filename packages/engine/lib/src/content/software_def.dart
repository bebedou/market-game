import '../core/fx.dart';
import '../core/money.dart';
import 'content_db.dart' show TalentDef, TalentLevelDef;

/// The one world market for software, and how its products compete for it:
/// see `SoftwareSystem`. A software company sells one product to customers
/// who pay a month each. Its people build the product: the market's
/// standard rises every month, and a product ahead of it draws far more of
/// the customers who change products, and loses fewer.
final class SoftwareDef implements TalentDef {
  const SoftwareDef({
    required this.customers,
    required this.ceiling,
    required this.price,
    required this.growth,
    required this.cycle,
    required this.standard,
    required this.rise,
    required this.startGap,
    required this.launchGap,
    required this.progress,
    required this.designerBuild,
    required this.decay,
    required this.hardness,
    required this.appeal,
    required this.draw,
    required this.drawFloor,
    required this.drawCap,
    required this.priceElasticity,
    required this.churn,
    required this.churnSteepness,
    required this.minChurn,
    required this.maxChurn,
    required this.marketingScale,
    required this.reachPerCustomer,
    required this.serving,
    required this.office,
    required this.maxPeople,
    required this.candidates,
    required this.candidateDays,
    required this.revealMonths,
    required this.levels,
    required this.firstNames,
    required this.lastNames,
    required this.baseMultiple,
    required this.growthMultiple,
    required this.minMultiple,
    required this.maxMultiple,
    required this.valuationCycle,
    required this.teamMonths,
    required this.teamPaceCap,
    required this.roundShares,
    required this.startupRounds,
    required this.roundMonths,
    required this.offerChance,
    required this.offerRevenue,
    required this.minPremium,
    required this.maxPremium,
    required this.offerDays,
    required this.foundingChance,
    required this.startupTeam,
    required this.startupMarketing,
    required this.startupPrice,
    required this.foldMonths,
    required this.foldCustomers,
    required this.startupNames,
    required this.paceSpread,
    required this.response,
    required this.rivals,
    required this.fields,
    required this.scaleUpRevenue,
    required this.companyGrowth,
    required this.companyMonths,
    required this.profitMultiple,
    required this.profitGrowthMultiple,
    required this.minProfitMultiple,
    required this.maxProfitMultiple,
    required this.phaseMonths,
    required this.ipLifeYears,
    required this.generationGap,
    required this.renewalStep,
    required this.renewalSpread,
    this.salesCandidates = 0,
    this.business,
    this.ventures,
    this.licensing,
  });

  /// Customers in the world at the start: everyone who pays for software.
  final int customers;

  /// The most customers the world's software can have: its growth slows as
  /// the market fills, and stops there (see `softwareTrend`).
  final int ceiling;

  /// What a customer pays a month on average at the start, at a price index
  /// of one.
  final Money price;

  /// The market's yearly growth in customers in a normal year, and how far
  /// the economy's demand moves it: one point of demand under normal takes
  /// [cycle] points off a year's growth.
  final Fx growth;
  final Fx cycle;

  /// Where the market's standard stands at the start, and how far it rises
  /// each month: 0.01 is a point. Products are levels against it.
  final Fx standard;
  final Fx rise;

  /// How far under the standard a new product starts, and how close to it
  /// its first version must be to sell.
  final Fx startGap;
  final Fx launchGap;

  /// The level a month's work of one unit of an engineer's power adds, the
  /// share of their power designers build with, the share each next person
  /// counts for, the best first, and how much harder progress gets the
  /// further ahead: one plus this times the lead.
  final Fx progress;
  final Fx designerBuild;
  final Fx decay;
  final Fx hardness;

  /// The appeal one unit of a designer's power adds to a product: points
  /// shoppers count as if it were that much further ahead.
  final Fx appeal;

  /// How steeply customers who change products go to the better ones: a
  /// product's pull is e to the power of this times its lead and appeal,
  /// kept between [drawFloor] and [drawCap].
  final Fx draw;
  final Fx drawFloor;
  final Fx drawCap;

  /// How a price under its field's draws more, and over it fewer: one plus
  /// this times how far the field's price over the product's is from one.
  /// At one, a product at two thirds of its field's price draws half as
  /// many again.
  final Fx priceElasticity;

  /// The share of its customers a product loses a month at the standard
  /// and the market's price, how fast that falls with lead and appeal, and
  /// the least and most it ever is.
  final Fx churn;
  final Fx churnSteepness;
  final Fx minChurn;
  final Fx maxChurn;

  /// The spend at which marketing reaches as many people as it costs in
  /// cents: reach grows as the square root of spend times this.
  final Money marketingScale;

  /// How many people marketing reaches for each customer it wins, for a
  /// product that draws as well as what the market's customers use. Those
  /// it doesn't win share out the rest by what customers say, so marketing
  /// works the same in a market of any size.
  final int reachPerCustomer;

  /// The share of its revenue serving its customers costs a product.
  final Fx serving;

  /// An office for one person a month, at a price index of one.
  final Money office;

  /// The most people a company's team holds.
  final int maxPeople;

  /// How many people the market for software people offers at a time, how
  /// many days one stays, and the months of work after which a person's
  /// true level shows.
  final int candidates;
  @override
  final int candidateDays;
  final int revealMonths;

  /// Software people's levels, the most ordinary first: their powers count
  /// for what they build, their salaries are software pay.
  @override
  final List<TalentLevelDef> levels;
  @override
  final List<String> firstNames;
  @override
  final List<String> lastNames;

  /// What a company is worth: a year's revenue times [baseMultiple] plus
  /// [growthMultiple] times its yearly growth, kept between [minMultiple]
  /// and [maxMultiple], and moved by the economy: one point of demand under
  /// normal takes [valuationCycle] points off the multiple's share. Before
  /// it sells much, it is worth [teamMonths] of its team's pay times how
  /// much faster than the standard its team builds, as a share of the
  /// standard's rise, at most [teamPaceCap]: nothing for a team that can't
  /// outpace it.
  final Fx baseMultiple;
  final Fx growthMultiple;
  final Fx minMultiple;
  final Fx maxMultiple;
  final Fx valuationCycle;
  final int teamMonths;
  final Fx teamPaceCap;

  /// The most of a company each funding round may sell, in order: the seed
  /// round, then Series A, B and so on. A start-up raises at most the first
  /// [startupRounds] of them, a scale-up the rest; a company none. Rounds
  /// are at least [roundMonths] apart.
  final List<Fx> roundShares;
  final int startupRounds;
  final int roundMonths;

  /// The chance each month that a rival offers to buy a company selling at
  /// least [offerRevenue] a month, at what it is worth times a premium
  /// between [minPremium] and [maxPremium]; the offer stands [offerDays].
  final Fx offerChance;
  final Money offerRevenue;
  final Fx minPremium;
  final Fx maxPremium;
  final int offerDays;

  /// The chance each month that a new rival starts up, the people its team
  /// is drawn from, what it spends on marketing a month and its price
  /// against the market's; it folds if it hasn't [foldCustomers] customers
  /// after [foldMonths].
  final Fx foundingChance;
  final int startupTeam;
  final Money startupMarketing;
  final Fx startupPrice;
  final int foldMonths;
  final int foldCustomers;
  final List<String> startupNames;

  /// How far a rival's pace wanders each month, as a share of its own, and
  /// how much it raises the lead it aims for in a month it lost customers.
  final Fx paceSpread;
  final Fx response;

  /// The rivals at the start: the named ones first, then everyone else in
  /// each field, as one rival a field.
  final List<SoftwareRivalDef> rivals;

  /// The fields the world market is split into, each a market of its own.
  final List<SoftwareFieldDef> fields;

  /// The stages a software company goes through (see `SoftwareStage`): a
  /// start-up becomes a scale-up once a year of its revenue comes to
  /// [scaleUpRevenue] at a price index of one, and a scale-up a company
  /// after [companyMonths] months in profit with its yearly growth under
  /// [companyGrowth], or once listed.
  final Money scaleUpRevenue;
  final Fx companyGrowth;
  final int companyMonths;

  /// What a company is worth at that stage: a year's profit times
  /// [profitMultiple] plus [profitGrowthMultiple] times its yearly growth,
  /// kept between [minProfitMultiple] and [maxProfitMultiple] and moved by
  /// the economy as the revenue multiple is; never less than a year's
  /// revenue at [minMultiple]. The change from a scale-up's valuation is
  /// phased in over [phaseMonths].
  final Fx profitMultiple;
  final Fx profitGrowthMultiple;
  final Fx minProfitMultiple;
  final Fx maxProfitMultiple;
  final int phaseMonths;

  /// The years over which intellectual property in use is amortised, at
  /// twice the straight-line rate as fittings are.
  final int ipLifeYears;

  /// How far under the IP in use a next generation starts.
  final Fx generationGap;

  /// What a rival's new generation adds to its level when it launches, and
  /// how far the age at which it launches one strays from its field's
  /// ageing, as a share of it either way.
  final Fx renewalStep;
  final Fx renewalSpread;

  /// How many sales people the market for software people offers at a
  /// time, beside its [candidates] who build.
  final int salesCandidates;

  /// How companies buy business software, if the scenario sells any: the
  /// fields with [SoftwareFieldDef.sectors].
  final SoftwareBusinessDef? business;

  /// How start-ups are funded, if the scenario lets anyone invest in them:
  /// without it, they start up and fold by formula alone.
  final SoftwareVenturesDef? ventures;

  /// How software companies license their IP to rivals and from them, if
  /// the scenario allows it.
  final SoftwareLicensingDef? licensing;

  /// The most of its company the next round may sell, after [raised]
  /// rounds; null once every round is raised.
  Fx? roundShare(int raised) =>
      raised < roundShares.length ? roundShares[raised] : null;
}

/// A field of the software market: what its products do for customers,
/// and so how they choose. Each is a market of its own, with its standard,
/// its customers and its rivals.
final class SoftwareFieldDef {
  const SoftwareFieldDef({
    required this.id,
    required this.share,
    required this.price,
    required this.churn,
    required this.rise,
    required this.draw,
    required this.reach,
    required this.ageing,
    this.sectors = const [],
  });

  /// Its key: `productivity`, `games`, `media` or `finance` in the
  /// scenario; the app names it.
  final String id;

  /// Its share of the world's customers at the start, and of the most
  /// there can be.
  final Fx share;

  /// What its customers pay against the market's average, how many of
  /// them leave a month, how fast its standard rises, how steeply those
  /// who change products go to the better ones, and how many people
  /// marketing reaches: each a multiple of the market's.
  final Fx price;
  final Fx churn;
  final Fx rise;
  final Fx draw;
  final Fx reach;

  /// The years over which an IP's age doubles how hard progress on it is:
  /// after that many years, a team builds it half as fast.
  final int ageing;

  /// For a field of business software, the stock market's sectors whose
  /// companies buy it, by key; empty for a field sold to consumers, which
  /// then has its [share] of the world's customers.
  final List<String> sectors;

  /// Whether companies buy it, by tenders and contracts.
  bool get business => sectors.isNotEmpty;
}

/// How companies buy business software (see `SoftwareTenders`): what they
/// spend, how they put it out to tender, and the contracts they sign.
final class SoftwareBusinessDef {
  const SoftwareBusinessDef({
    required this.seatPrice,
    required this.softwareShare,
    required this.tenders,
    required this.minLot,
    required this.maxLot,
    required this.minYears,
    required this.maxYears,
    required this.minFloor,
    required this.maxFloor,
    required this.openDays,
    required this.openLot,
    required this.references,
    required this.serving,
    required this.quality,
    required this.salesEdge,
    required this.maxSalesEdge,
    required this.pushBack,
    required this.ease,
    required this.maxDiscount,
    required this.bidSpread,
    required this.renewPrice,
    required this.keptMonths,
  });

  /// What a seat costs a month at a price index of one, before a field's
  /// [SoftwareFieldDef.price].
  final Money seatPrice;

  /// The share of what a company spends on IT services that buys software
  /// products: its budget is its revenue times its sector's IT spend
  /// (`SectorDef.it`) times this.
  final Fx softwareShare;

  /// The tenders a field opens a month, each for one of its buyers drawn
  /// at random: a lot of [minLot] to [maxLot] of its budget, for [minYears]
  /// to [maxYears], asking a lead over the standard from [minFloor] to
  /// [maxFloor], open [openDays].
  final int tenders;
  final Fx minLot;
  final Fx maxLot;
  final int minYears;
  final int maxYears;
  final Fx minFloor;
  final Fx maxFloor;
  final int openDays;

  /// A lot worth less than [openLot] a year, at a price index of one, is
  /// open to any vendor; a bigger one only to vendors whose contracts come
  /// to [references] of its value a year.
  final Money openLot;
  final Fx references;

  /// The share of a contract's revenue its implementation and support
  /// cost.
  final Fx serving;

  /// How much a bid's lead over the floor counts against its price: a bid
  /// is weighed at its price times e to the minus this times that lead,
  /// less its sales edge.
  final Fx quality;

  /// The sales edge a unit of sales people's power gives a bid, as a share
  /// off its weighed price, and the most it gives.
  final Fx salesEdge;
  final Fx maxSalesEdge;

  /// How far a named rival deepens its discount on losing a tender to the
  /// player, and eases it on winning one, the deepest it goes, and how far
  /// each rival's bid strays either way.
  final Fx pushBack;
  final Fx ease;
  final Fx maxDiscount;
  final Fx bidSpread;

  /// A contract renews at its end if its software still meets its floor
  /// and its price is at most [renewPrice] times the field's; otherwise its
  /// buyer puts it out to tender again.
  final Fx renewPrice;

  /// The months a closed tender stays on record, for the results shown.
  final int keptMonths;
}

/// A rival at the start: its field, its share of the world's customers,
/// how far it is over its field's standard, its price against its field's,
/// the share of its revenue it spends on marketing, and the years its IP
/// has been in use. [rest] is everyone else in its field, as one.
final class SoftwareRivalDef {
  const SoftwareRivalDef({
    required this.name,
    required this.field,
    required this.share,
    required this.lead,
    required this.price,
    required this.marketing,
    this.age = 0,
    this.rest = false,
  });

  final String name;

  /// Its place in [SoftwareDef.fields].
  final int field;
  final Fx share;
  final Fx lead;
  final Fx price;
  final Fx marketing;
  final int age;
  final bool rest;
}

/// How start-ups are founded, funded and sold (see `Startups`): each has a
/// named team from the market for software people, cash its founders put
/// in, and raises rounds by the stage it has reached, as a player's
/// software company does, open to the player for [roundDays].
final class SoftwareVenturesDef {
  const SoftwareVenturesDef({
    required this.teamMin,
    required this.foundersMonths,
    required this.roundBelowMonths,
    required this.roundDays,
    required this.hireMonths,
    required this.marketingShare,
    required this.exitChance,
    required this.buyPremium,
    required this.sellDiscount,
    required this.exitRevenue,
    required this.earlyPremium,
    this.valuationFloor = Money.zero,
    this.exitMultiple,
    this.roundRunway = 0,
  });

  /// The fewest people a start-up starts with; the most is
  /// [SoftwareDef.startupTeam].
  final int teamMin;

  /// The months of its costs its founders put in.
  final int foundersMonths;

  /// The months of its costs below which it opens a round, and how long a
  /// round stays open.
  final int roundBelowMonths;
  final int roundDays;

  /// The months of its costs, with one more person, its cash must cover
  /// for it to hire that person.
  final int hireMonths;

  /// The share of its cash it spends on marketing a month once it sells.
  final Fx marketingShare;

  /// The chance a month that its field's leading named rival buys it,
  /// once it bills [exitRevenue] a year.
  final Fx exitChance;

  /// What its holders accept from a buyer, as times what it is worth.
  final Fx buyPremium;

  /// How far under a round's price a stake sold into it goes.
  final Fx sellDiscount;

  /// The revenue a year, at a price index of one, past which its field's
  /// leading named rival may buy it.
  final Money exitRevenue;

  /// What investors pay for the team of a start-up still at the start-up
  /// stage, as times what it would be worth in a player's company: the
  /// chance a team that outpaces the market becomes far more.
  final Fx earlyPremium;

  /// The least investors value a start-up at in a round, at a price index
  /// of one, while it is at the start-up stage.
  final Money valuationFloor;

  /// The most a buyer pays for a start-up, as times a year of its revenue;
  /// no limit if null.
  final Fx? exitMultiple;

  /// The months of its loss a round raises, selling the share that buys
  /// at its valuation, at most what its stage allows; zero to sell the
  /// most its stage allows.
  final int roundRunway;
}

/// How software companies license their IP (see `Licences`): a rival
/// behind a player's software asks to license one of its IPs and pays a
/// royalty on its revenue for [years]; a player's software may license a
/// named rival's previous generation for [inYears].
final class SoftwareLicensingDef {
  const SoftwareLicensingDef({
    required this.gap,
    required this.years,
    required this.perPoint,
    required this.maxRoyalty,
    required this.minGain,
    required this.chance,
    required this.offerDays,
    required this.inGap,
    required this.inYears,
  });

  /// How far under a licensed IP's level the licensee's product comes to.
  final Fx gap;

  /// How long a licence out runs.
  final int years;

  /// The royalty, as a share of the licensee's revenue, for each point of
  /// level a licence gives it, and the most it comes to.
  final Fx perPoint;
  final Fx maxRoyalty;

  /// The least a licence must lift a rival for it to ask, and the chance a
  /// month that one which would asks.
  final Fx minGain;
  final Fx chance;

  /// How long an offer stands.
  final int offerDays;

  /// How far under a licensed-in IP's level a product starts, and how long
  /// a licence in runs.
  final Fx inGap;
  final int inYears;
}
