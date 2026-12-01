@TestOn('vm')
library;

import 'dart:io';

import 'package:engine/engine.dart';
import 'package:engine/src/state/invariants.dart';
import 'package:test/test.dart';

final _table = loadCountryTable(
  // Without head office costs or prospects: the pace alone.
  File('../../content/countries/euro.json')
      .readAsStringSync()
      .replaceFirst(RegExp(r'"headOffice": "[0-9.]+"'), '"headOffice": "0"')
      .replaceFirst(
        RegExp(r'"prospectSpread": "[0-9.]+"'),
        '"prospectSpread": "0"',
      )
      .replaceFirst(
        RegExp(r'"prospectShock": "[0-9.]+"'),
        '"prospectShock": "0"',
      ),
  File('../../content/countries/calibration.json').readAsStringSync(),
);

final _json = File('../../content/scenarios/prototype.json').readAsStringSync();

/// The scenario with the national figures, its player rich, and critical
/// mass at [critical] of a trade.
ContentDb _scenario({String critical = '0.05'}) => loadScenario(
  _json
      .replaceFirst(
        '"name": "You", "cash": "20000.00"',
        '"name": "You", "cash": "10000000.00"',
      )
      .replaceFirst('"criticalShare": "0.05"', '"criticalShare": "$critical"'),
  national: _table,
);

final _content = _scenario();
final _player = _content.player;
const _company = CompanyId(0);
final _france = _content.countries.firstWhere((c) => c.key == 'fr').id;
final _grocer = _content.strategies.firstWhere((s) => s.key == 'balanced');

DirectorGradeDef _grade(String key) =>
    _content.directors!.grades.firstWhere((g) => g.key == key);

Simulation _game(ContentDb content) {
  final game = Simulation.newGame(content, seed: 1, citiesAsleep: true);
  game.submit(
    InjectCapital(
      _player,
      company: _company,
      amount: Money.parse('8000000.00'),
    ),
  );
  expect(game.step().rejections, isEmpty);
  return game;
}

void _advance(Simulation game, int days) {
  for (var i = 0; i < days; i++) {
    game.step();
  }
}

/// The number of shops [rate] would open in France this month for [game]'s
/// company, as its director's brief would have it.
int _budget(Simulation game, ContentDb content, Fx rate) {
  final view = game.observe(_player);
  final france = view.national.firstWhere((n) => n.country == _france);
  return nationalBudget(
    view,
    content,
    view.companies.first,
    france,
    france.tradeOf(content, _grocer.format)!,
    rate,
  );
}

/// Opens 100 French grocers for [game]'s company and lets them trade.
void _hundred(Simulation game) {
  for (var r = 0; r < 5; r++) {
    game.submit(
      OpenNational(
        _player,
        company: _company,
        country: _france,
        region: r,
        format: _grocer.format,
        strategy: _grocer.id,
        count: 20,
      ),
    );
  }
  expect(game.step().rejections, isEmpty);
  _advance(game, 40);
}

void main() {
  test('each grade grows a chain as fast as it runs well', () {
    expect(_grade('promoted').growth, Fx.parse('0.010'));
    expect(_grade('seasoned').growth, Fx.parse('0.025'));
    expect(_grade('star').growth, Fx.parse('0.04'));
  });

  test("a chain's share of a country's market stays sound however big the "
      'market grows', () {
    // France's groceries by 2047 in the owner's game: 450 billion a year.
    final market = Money.parse('450609153036.00');
    expect(
      shareOfMarket(Money.parse('22530457651.80'), market),
      Fx.parse('0.05'),
    );
    expect(shareOfMarket(Money.zero, market), Fx.zero);
    // Far bigger still, as inflation goes on.
    expect(
      shareOfMarket(
        Money.parse('3000000000000.00'),
        Money.parse('30000000000000.00'),
      ),
      Fx.parse('0.10'),
    );
    // Small markets keep every euro.
    expect(
      shareOfMarket(Money.parse('1.00'), Money.parse('3.00')),
      Fx.parse('0.3333'),
    );
  });

  test("a month's openings are a share of the chain's shops, at least one", () {
    final game = _game(_content);
    // One shop in Lyon: still one a month; none at no rate.
    expect(_budget(game, _content, Fx.parse('0.06')), 1);
    expect(_budget(game, _content, Fx.zero), 0);
    _hundred(game);
    // A hundred and one shops at 6% a month, far from critical mass.
    expect(_budget(game, _content, Fx.parse('0.06')), 6);
  });

  test('growth slows as the chain nears critical mass in its trade', () {
    final tiny = _scenario(critical: '0.0001');
    final game = _game(tiny);
    _hundred(game);
    // Its hundred shops are already well past so small a share.
    expect(_budget(game, tiny, Fx.parse('0.06')), lessThan(4));
  });

  test('a star compounds faster than a promoted manager', () {
    int grown(String grade) {
      final game = _game(_content);
      // From a hundred shops, where the rates tell.
      _hundred(game);
      game.submit(
        HireDirector(
          _player,
          company: _company,
          grade: _grade(grade).id,
          strategy: _grocer.id,
          managerGrade: _content.managers.grades.last.id,
          growth: Growth.open,
          payout: false,
          nationalAuto: true,
        ),
      );
      _advance(game, 365);
      expect(invariantViolations(game.world), isEmpty);
      var shops = 0;
      for (final country in game.national!.countries) {
        for (final block in country.blocks) {
          if (block.company == 0) shops += block.stores;
        }
      }
      return shops;
    }

    final star = grown('star');
    final promoted = grown('promoted');
    // About a hundred more in a year against a score.
    expect(star - 100, greaterThan((promoted - 100) * 2));
    expect(promoted, greaterThan(100));
  });

  test("pushed past their pace, a director's shops are run worse", () {
    final game = _game(_content);
    _hundred(game);
    HireDirector hire({bool auto = false}) => HireDirector(
      _player,
      company: _company,
      grade: _grade('promoted').id,
      strategy: _grocer.id,
      managerGrade: _content.managers.grades.last.id,
      growth: Growth.open,
      payout: false,
      nationalRate: auto ? Fx.zero : Fx.parse('0.06'),
      nationalAuto: auto,
    );
    game.submit(hire());
    _advance(game, 40);
    final france = _table.countries.indexWhere((c) => c.key == 'fr');
    final block = game.national!.countries[france].blocks.single;
    // Six times their pace: five times over.
    expect(block.strain, Fx.parse('5'));
    expect(strainFactor(block.strain) < Fx.parse('0.40'), isTrue);
    game.submit(hire(auto: true));
    _advance(game, 40);
    expect(block.strain, Fx.zero);
    expect(strainFactor(block.strain), Fx.one);
  });

  test(
    'a director runs the company by formula: on the first of the month, '
    'its shop in Lyon joins its shops of the kind in Auvergne-Rhône-Alpes',
    () {
      final game = _game(_content);
      _advance(game, 20);
      final store = game.world.stores.singleWhere(
        (s) => s.company == _company && s.isTrading,
      );
      final company = game.world.companies[_company.index];
      game.submit(
        HireDirector(
          _player,
          company: _company,
          grade: _grade('seasoned').id,
          strategy: _grocer.id,
          managerGrade: _content.managers.grades.last.id,
          growth: Growth.none,
          payout: false,
        ),
      );
      // The director runs it in full until the month is out.
      var day = game.step();
      expect(day.events.whereType<StoreAbsorbed>(), isEmpty);
      expect(store.status, StoreStatus.open);
      while (!day.day.isFirstOfMonth) {
        day = game.step();
      }
      final absorbed = day.events.whereType<StoreAbsorbed>().single;
      expect(absorbed.store, store.id);
      expect(store.status, StoreStatus.closed);
      // Its stock went at cost, nothing written off.
      expect(company.accounts[AccountKind.inventory], Money.zero);
      expect(
        day.entries.where(
          (e) =>
              e.party == (type: PartyType.company, index: _company.index) &&
              e.debit == AccountKind.writeOffs,
        ),
        isEmpty,
      );
      final france = _table.countries.indexWhere((c) => c.key == 'fr');
      final region = _table.countries[france].regions.indexWhere(
        (r) => r.key == 'FRK',
      );
      expect(absorbed.region, region);
      final block = game.national!.countries[france].blocks.single;
      expect(block.company, _company.index);
      expect(block.regions[region].settled, 1);
      expect(block.stores, 1);
      // It trades by formula from that day, in the company's books.
      expect(block.months.last.start, day.day);
      expect(block.months.last.sales > Money.zero, isTrue);
      _advance(game, 45);
      expect(
        game.world.stores.where((s) => s.company == _company && s.isTrading),
        isEmpty,
      );
      expect(invariantViolations(game.world), isEmpty);
    },
  );

  test('a brief to grow at a rate is saved and read', () {
    final game = _game(_content);
    game.submit(
      HireDirector(
        _player,
        company: _company,
        grade: _grade('seasoned').id,
        strategy: _grocer.id,
        managerGrade: _content.managers.grades.last.id,
        growth: Growth.open,
        payout: false,
        nationalRate: Fx.parse('0.04'),
      ),
    );
    _advance(game, 3);
    final loaded = Simulation.load(_content, game.save());
    final director = loaded.world.companies[0].director!;
    expect(director.nationalRate, Fx.parse('0.04'));
    expect(director.nationalAuto, isFalse);
    expect(loaded.stateHash(), game.stateHash());
  });

  test('better goods from its plant draw a chain more, as far as the plant '
      'can supply it', () {
    final game = _game(_content);
    _hundred(game);
    final drinks = _content.factories!.kinds.firstWhere(
      (kind) => kind.key == 'drinks',
    );
    game.submit(
      BuildFactory(
        _player,
        kind: drinks.id,
        country: _france,
        name: 'Plant',
        company: _company,
        shifts: 1,
      ),
    );
    expect(game.step().rejections, isEmpty);
    final france = _table.countries.indexWhere((c) => c.key == 'fr');
    final block = game.national!.countries[france].blocks.single;
    _advance(game, 130);
    expect(block.quality, Fx.zero);
    final plant = game.world.factories.single;
    for (final product in _content.products) {
      if (product.category == drinks.category) {
        plant.lineFor(product.id).lead = Fx.parse('0.30');
      }
    }
    _advance(game, 31);
    final one = block.quality;
    expect(one > Fx.zero, isTrue);
    // Drinks are a part of what a grocer sells, and one shift can't make
    // a hundred shops' worth: far less than the lead times the pull.
    expect(one < Fx.parse('0.30'), isTrue);
    game.submit(SetFactoryShifts(_player, factory: plant.id, shifts: 3));
    _advance(game, 31);
    // The market caught up a little; three shifts cover three times more.
    expect(block.quality > one, isTrue);
    final loaded = Simulation.load(_content, game.save());
    expect(loaded.stateHash(), game.stateHash());
  });
}
