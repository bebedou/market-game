@TestOn('vm')
library;

import 'dart:io';

import 'package:engine/engine.dart';
import 'package:engine/src/accounting/ledger.dart';
import 'package:engine/src/state/entities.dart' show Company;
import 'package:engine/src/state/invariants.dart';
import 'package:engine/src/state/software.dart';
import 'package:engine/src/state/startup_rules.dart';
import 'package:engine/src/state/startups.dart';
import 'package:engine/src/state/talent.dart';
import 'package:test/test.dart';

final _json = File('../../content/scenarios/prototype.json').readAsStringSync();
final _countries = File('../../content/countries/euro.json').readAsStringSync();
final _calibration = File(
  '../../content/countries/calibration.json',
).readAsStringSync();
final _stocks = File('../../content/stocks/companies.json').readAsStringSync();

/// The prototype with the countries and the stock market, its software
/// settings changed by [edits], each a pair of what to find and what to
/// put in its place.
ContentDb _content([List<(String, String)> edits = const []]) {
  var json = _json;
  for (final (from, to) in edits) {
    expect(json.contains(from), isTrue, reason: from);
    json = json.replaceFirst(from, to);
  }
  return loadScenario(
    json,
    national: loadCountryTable(_countries, _calibration),
    stocks: _stocks,
  );
}

final _plain = _content();

/// A holding start on [content], stepped to the first start-up founded.
Simulation _withStartup([ContentDb? content]) {
  final game = Simulation.newGame(
    content ?? _plain,
    seed: 1,
    start: const GameStart.holding('Holding'),
    citiesAsleep: true,
  );
  for (var day = 0; day < 400; day++) {
    game.step();
    if (game.world.softwareMarket!.rivals.any((r) => r.venture != null)) {
      return game;
    }
  }
  fail('No start-up was founded within 400 days');
}

SoftwareRival _startup(Simulation game) =>
    game.world.softwareMarket!.rivals.lastWhere((r) => r.venture != null);

void _toNextMonth(Simulation game) {
  do {
    game.step();
  } while (!game.today.isFirstOfMonth);
  game.step();
}

/// Gives [party] [amount] of cash from beyond the simulation.
void _fund(Simulation game, LedgerParty party, Money amount) {
  Ledger(game.today).pay(
    payer: game.world.elsewhere,
    payerAccount: AccountKind.investments,
    payee: party,
    payeeAccount: AccountKind.equity,
    amount: amount,
    reason: EntryReason.capitalInjection,
  );
}

/// The royalties [company] is paid from today to the second of next month.
Money _royaltiesTo(Simulation game, Company company) {
  var royalties = Money.zero;
  void count(TickResult result) {
    for (final entry in result.entries) {
      if (entry.reason == EntryReason.royalty &&
          entry.party == company.partyRef &&
          entry.credit == AccountKind.revenue) {
        royalties += entry.amount;
      }
    }
  }

  do {
    count(game.step());
  } while (!game.today.isFirstOfMonth);
  count(game.step());
  return royalties;
}

String? _refusal(Simulation game, Command command) {
  game.submit(command);
  return game.step().rejections.singleOrNull?.reason.key;
}

void main() {
  test('the prototype funds start-ups and licenses IP', () {
    final def = _plain.software!;
    expect(def.ventures, isNotNull);
    expect(def.licensing, isNotNull);
  });

  test('a start-up is founded with a named team on its payroll and its '
      "founders' cash", () {
    final game = _withStartup();
    final rival = _startup(game);
    final venture = rival.venture!;
    final people = venturePeople(game.world, rival.id);
    final def = game.content.software!;
    expect(
      people.length,
      inInclusiveRange(def.ventures!.teamMin, def.startupTeam),
    );
    expect(people.first.role, KeyRole.engineer);
    expect(venture.cash > Money.zero, isTrue);
    expect(rival.pace > Fx.zero, isTrue);
    expect(venture.investors, Fx.zero);
    expect(invariantViolations(game.world), isEmpty);
  });

  test('low on cash, a start-up opens a round; the money the player puts '
      'in buys its part at the close, everyone before diluted', () {
    final game = _withStartup();
    final rival = _startup(game);
    final venture = rival.venture!;
    venture.cash = const Money(100);
    _toNextMonth(game);
    final round = venture.round!;
    expect(round.series, 0);
    expect(round.money > Money.zero, isTrue);
    final half = Money(round.money.cents ~/ 2);
    final player = game.world.persons[game.world.player.index];
    _fund(game, player, half);
    final cash = player.accounts[AccountKind.cash];
    expect(
      _refusal(
        game,
        InvestInStartup(game.world.player, rival: rival.id, money: half),
      ),
      isNull,
    );
    expect(player.accounts[AccountKind.cash], cash - half);
    expect(
      _refusal(
        game,
        InvestInStartup(game.world.player, rival: rival.id, money: round.money),
      ),
      'moreThanTheRound',
    );
    while (venture.round != null) {
      game.step();
    }
    final stake = venture.stakeOf(holdingOwner)!;
    expect(stake.cost, half);
    expect(stake.share.raw, closeTo(round.share.raw ~/ 2, 2));
    expect(venture.investors, round.share);
    expect(venture.rounds.single.money, round.money);
    expect(
      game.observe(game.world.player).ventures,
      lastRoundValue(venture).times(stake.share),
    );
    expect(invariantViolations(game.world), isEmpty);
  });

  test('a stake sold into a round goes at a fifth under its price', () {
    final game = _withStartup();
    final rival = _startup(game);
    final venture = rival.venture!;
    venture
      ..stakes.add(
        VentureStake(
          owner: holdingOwner,
          share: Fx.parse('0.10'),
          cost: Money.zero,
        ),
      )
      ..cash = const Money(100);
    _toNextMonth(game);
    final round = venture.round!;
    expect(
      _refusal(game, SellStartupStake(game.world.player, rival: rival.id)),
      isNull,
    );
    final stake = venture.stakes.single;
    expect(stake.held, isFalse);
    expect(
      stake.proceeds,
      round.value.times(Fx.parse('0.10')).times(Fx.parse('0.80')),
    );
  });

  test('unfunded, a start-up folds: its people go back on the market and '
      'stakes in it are written off', () {
    final game = _withStartup();
    final rival = _startup(game);
    final venture = rival.venture!;
    final people = venturePeople(game.world, rival.id);
    // Seed and Series A raised, and no revenue: no one funds it further.
    for (final series in [0, 1]) {
      venture.rounds.add(
        FundingRound(
          day: game.today,
          money: Money.zero,
          share: Fx.zero,
          value: Money.zero,
          series: series,
        ),
      );
    }
    final player = game.world.persons[game.world.player.index];
    final cost = Money.parse('1000.00');
    // Bought as the holding pays for a stake.
    Ledger(game.today).pay(
      payer: player,
      payerAccount: AccountKind.investments,
      payee: game.world.elsewhere,
      payeeAccount: AccountKind.investments,
      amount: cost,
      reason: EntryReason.ventureInvestment,
    );
    venture
      ..stakes.add(
        VentureStake(owner: holdingOwner, share: Fx.parse('0.10'), cost: cost),
      )
      ..cash = -const Money(100);
    _toNextMonth(game);
    expect(venture.end, VentureEnd.folded);
    expect(rival.status, RivalStatus.folded);
    for (final person in people) {
      expect(person.status, KeyStatus.candidate);
      expect(person.rival, isNull);
    }
    expect(venture.stakes.single.proceeds, Money.zero);
    expect(player.accounts[AccountKind.writeOffs], cost);
    expect(invariantViolations(game.world), isEmpty);
  });

  test("billing enough, a start-up is bought by its field's leader and "
      'stakes are paid their share', () {
    final game = _withStartup(
      _content([('"exitChance": "0.15"', '"exitChance": "1"')]),
    );
    final rival = _startup(game);
    final venture = rival.venture!;
    final market = game.world.softwareMarket!;
    final leader = fieldLeader(market, rival.field)!;
    rival
      ..status = RivalStatus.selling
      ..launchedOn = game.today
      ..level = leader.level + Fx.parse('0.05')
      ..customers = 500000;
    venture.stakes.add(
      VentureStake(
        owner: holdingOwner,
        share: Fx.parse('0.10'),
        cost: Money.zero,
      ),
    );
    final before = leader.customers;
    _toNextMonth(game);
    expect(venture.end, VentureEnd.sold);
    expect(venture.buyer, leader.id);
    expect(
      venture.stakes.single.proceeds,
      venture.price!.times(Fx.parse('0.10')),
    );
    expect(leader.customers >= before, isTrue);
    expect(invariantViolations(game.world), isEmpty);
  });

  test('bought outright by the holding, a start-up becomes a software '
      'company of its own with its people, its IP and its cash', () {
    final game = _withStartup();
    final rival = _startup(game);
    final venture = rival.venture!;
    final people = venturePeople(game.world, rival.id);
    final cash = venture.cash;
    final ipBook = venture.ipBook;
    final asking = ventureAsking(
      game.world,
      game.content,
      game.content.software!,
      rival,
    );
    _fund(game, game.world.persons[game.world.player.index], asking);
    expect(
      _refusal(game, BuyStartup(game.world.player, rival: rival.id)),
      isNull,
    );
    final software = game.world.software.single;
    final company = game.world.companies[software.company.index];
    expect(software.name, rival.name);
    expect(software.field, rival.field);
    expect(company.parent, isNull);
    expect(company.injected, asking);
    for (final person in people) {
      expect(person.software, software.id);
      expect(person.status, KeyStatus.employed);
    }
    // Its IP at what the start-up's cost, the rest of the price over its
    // cash goodwill; a day's work since onto the IP.
    expect(company.accounts[AccountKind.intangibles], software.ipBook);
    expect(
      company.accounts[AccountKind.businessAssets],
      asking - cash - ipBook,
    );
    expect(venture.end, VentureEnd.bought);
    expect(rival.status, RivalStatus.folded);
    expect(invariantViolations(game.world), isEmpty);
    _toNextMonth(game);
    expect(invariantViolations(game.world), isEmpty);
  });

  test("bought by the player's software in its field, a start-up's people "
      'join it and the further ahead IP is kept', () {
    final game = _withStartup();
    final rival = _startup(game);
    final player = game.world.player;
    game.submit(
      StartSoftware(
        player,
        name: 'Tessel',
        country: game.content.countries.first.id,
        capital: game.observe(player).cash,
        field: rival.field,
      ),
    );
    game.step();
    final software = game.world.software.single;
    rival.level = software.level + Fx.parse('0.05');
    _fund(
      game,
      game.world.companies[software.company.index],
      ventureAsking(game.world, game.content, game.content.software!, rival),
    );
    final people = venturePeople(game.world, rival.id);
    expect(
      _refusal(
        game,
        BuyStartup(player, rival: rival.id, company: software.company),
      ),
      isNull,
    );
    expect(game.world.software, hasLength(1));
    expect(softwarePeopleOf(game, software), containsAll(people));
    expect(software.level, rival.level);
    expect(software.ips.first.status, IpStatus.retired);
    expect(invariantViolations(game.world), isEmpty);
  });

  group('licensing', () {
    /// A holding's software selling well ahead in [field], on content where
    /// rivals always ask; on the first of a month.
    (Simulation, Software) selling({String field = 'productivity'}) {
      final content = _content([('"chance": "0.10"', '"chance": "1"')]);
      final game = Simulation.newGame(
        content,
        seed: 1,
        start: const GameStart.holding('Holding'),
        citiesAsleep: true,
      );
      final player = game.world.player;
      game.submit(
        StartSoftware(
          player,
          name: 'Tessel',
          country: content.countries.first.id,
          capital: game.observe(player).cash,
          field: content.software!.fields.indexWhere((f) => f.id == field),
        ),
      );
      game.step();
      final software = game.world.software.single;
      final standard =
          game.world.softwareMarket!.fields[software.field].standard;
      software
        ..status = SoftwareStatus.selling
        ..launchedOn = game.today
        ..customers = 1000;
      software.current
        ..status = IpStatus.inUse
        ..launchedOn = game.today
        ..level = standard + Fx.parse('0.30');
      _toNextMonth(game);
      return (game, software);
    }

    test('a rival behind asks to license an IP; licensed, it is lifted and '
        'pays its royalty every month', () {
      final (game, software) = selling();
      final market = game.world.softwareMarket!;
      final licence = market.licences.firstWhere((l) => l.outward);
      expect(licence.status, LicenceStatus.offered);
      final rival = market.rivals[licence.rival.index];
      expect(licence.level > rival.level, isTrue);
      expect(licence.royalty > Fx.zero, isTrue);
      expect(
        _refusal(
          game,
          AnswerLicence(
            game.world.player,
            licence: licence.number,
            answer: LicenceAnswer.license,
          ),
        ),
        isNull,
      );
      expect(licence.status, LicenceStatus.running);
      expect(rival.level, licence.level);
      final company = game.world.companies[software.company.index];
      final royalties = _royaltiesTo(game, company);
      expect(licence.paid > Money.zero, isTrue);
      expect(royalties, licence.paid);
      expect(invariantViolations(game.world), isEmpty);
    });

    test('a retired IP asked for may be sold outright instead', () {
      final (game, software) = selling();
      final market = game.world.softwareMarket!;
      final licence = market.licences.firstWhere((l) => l.outward);
      // As if the IP asked for had been replaced since.
      software.ips
              .firstWhere((ip) => ip.generation == licence.generation)
              .status =
          IpStatus.retired;
      expect(
        _refusal(
          game,
          AnswerLicence(
            game.world.player,
            licence: licence.number,
            answer: LicenceAnswer.sell,
          ),
        ),
        licence.price > Money.zero ? isNull : 'ipInUse',
      );
    });

    test("software building its first version licenses a named rival's "
        'previous generation and pays royalties on its revenue', () {
      final game = Simulation.newGame(
        _plain,
        seed: 1,
        start: const GameStart.holding('Holding'),
        citiesAsleep: true,
      );
      final player = game.world.player;
      game.submit(
        StartSoftware(
          player,
          name: 'Tessel',
          country: _plain.countries.first.id,
          capital: game.observe(player).cash,
        ),
      );
      game.step();
      final software = game.world.software.single;
      final market = game.world.softwareMarket!;
      final named = market.rivals.firstWhere(
        (r) => !r.rest && r.field == software.field && r.selling,
      );
      final before = software.level;
      expect(
        _refusal(
          game,
          LicenseRivalIp(player, software: software.id, rival: named.id),
        ),
        isNull,
      );
      final def = _plain.software!;
      expect(
        software.level,
        named.level - def.renewalStep - def.licensing!.inGap,
      );
      expect(software.level > before, isTrue);
      final licence = market.licences.single;
      expect(licence.outward, isFalse);
      expect(licence.running, isTrue);
      expect(
        _refusal(
          game,
          LicenseRivalIp(player, software: software.id, rival: named.id),
        ),
        'licenceRunning',
      );
    });
  });

  test('a game with start-ups and licences saves and loads the same', () {
    final game = _withStartup();
    final rival = _startup(game);
    rival.venture!.cash = const Money(100);
    _toNextMonth(game);
    final quarter = Money(rival.venture!.round!.money.cents ~/ 4);
    _fund(game, game.world.persons[game.world.player.index], quarter);
    game.submit(
      InvestInStartup(game.world.player, rival: rival.id, money: quarter),
    );
    game.step();
    final file = game.save();
    final loaded = Simulation.load(game.content, file);
    expect(loaded.stateHash(), game.stateHash());
    expect(loaded.save().bytes, file.bytes);
  });
}

List<KeyPerson> softwarePeopleOf(Simulation game, Software software) => [
  for (final person in game.world.keyPeople)
    if (person.status == KeyStatus.employed && person.software == software.id)
      person,
];
