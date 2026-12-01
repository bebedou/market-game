// What a chain's size costs it and how a trade's prospects differ between
// games: a bigger chain's head office costs more a shop, so the next shop
// it opens earns it less; each game draws its own prospects for each
// trade in each country; and no shop sells more than it can.
@TestOn('vm')
library;

import 'dart:io';

import 'package:engine/engine.dart';
import 'package:test/test.dart';

final _euro = File('../../content/countries/euro.json').readAsStringSync();
final _calibration = File(
  '../../content/countries/calibration.json',
).readAsStringSync();
final _json = File('../../content/scenarios/prototype.json').readAsStringSync();

final _table = loadCountryTable(_euro, _calibration);
final _content = loadScenario(
  _json.replaceFirst(
    '"name": "You", "cash": "20000.00"',
    '"name": "You", "cash": "50000000.00"',
  ),
  national: loadCountryTable(
    _euro.replaceFirst('"ceiling": "0.10"', '"ceiling": "1"'),
    _calibration,
  ),
);
final _grocer = _content.strategies.firstWhere((s) => s.key == 'balanced');
final _france = _content.countries.firstWhere((c) => c.key == 'fr').id;

Simulation _game({int seed = 1}) {
  final game = Simulation.newGame(_content, seed: seed, citiesAsleep: true);
  game.submit(
    InjectCapital(
      _content.player,
      company: const CompanyId(0),
      amount: Money.parse('40000000.00'),
    ),
  );
  expect(game.step().rejections, isEmpty);
  return game;
}

void main() {
  test("a chain's head office costs a growing share of its sales as its "
      'shops of a trade in a country grow', () {
    final economy = _game().world.national!;
    expect(economy.headOfficeShare(0), Fx.zero);
    final twenty = economy.headOfficeShare(20);
    final hundred = economy.headOfficeShare(100);
    final thousand = economy.headOfficeShare(1000);
    // One doubling past twenty shops: the table's share.
    expect(twenty.raw, closeTo(_table.regional.headOffice.raw, 2));
    expect(hundred > twenty, isTrue);
    expect(thousand > hundred, isTrue);
    // log2(51) doublings at a thousand shops.
    expect(
      thousand.raw,
      closeTo(_table.regional.headOffice.raw * 567 ~/ 100, 3),
    );
  });

  test("a big chain's next shop is judged to earn less than a small "
      "one's", () {
    final game = _game();
    final player = _content.player;
    NationalCountryView france() => game
        .observe(player)
        .national
        .firstWhere((country) => country.country == _france);
    Fx margin() {
      final shop = france().newShop(
        _content,
        company: const CompanyId(0),
        format: _grocer.format,
        strategy: _grocer.id,
        region: 0,
      );
      return Fx.raw(shop.profit.cents * Fx.scale ~/ shop.sales.cents);
    }

    for (var i = 0; i < 3; i++) {
      game.submit(
        OpenNational(
          player,
          company: const CompanyId(0),
          country: _france,
          region: 0,
          format: _grocer.format,
          strategy: _grocer.id,
          count: 5,
        ),
      );
    }
    expect(game.step().rejections, isEmpty);
    final small = margin();
    for (var region = 1; region < 8; region++) {
      for (var i = 0; i < 3; i++) {
        game.submit(
          OpenNational(
            player,
            company: const CompanyId(0),
            country: _france,
            region: region,
            format: _grocer.format,
            strategy: _grocer.id,
            count: 20,
          ),
        );
      }
    }
    expect(game.step().rejections, isEmpty);
    expect(margin() < small, isTrue);
  });

  test("a trade's prospects in a country differ from game to game, and "
      'stay near normal', () {
    final one = _game(seed: 1).world.national!;
    final two = _game(seed: 2).world.national!;
    final france = _table.countries.firstWhere((c) => c.key == 'fr');
    var differ = 0;
    for (var t = 0; t < _table.trades.length; t++) {
      final a = one.prospectsOf(france, t);
      final b = two.prospectsOf(france, t);
      if (a != b) differ++;
      for (final level in [a, b]) {
        expect(level >= Fx.one - _table.regional.prospectSpread, isTrue);
        expect(level <= Fx.one + _table.regional.prospectSpread, isTrue);
      }
    }
    expect(differ, greaterThan(0));
  });

  test('a shop sells no more than its capacity, however few shops of its '
      'trade are left around it', () {
    // A capacity of a fifth of a normal shop's sales: every shop is held
    // to it.
    final content = loadScenario(
      _json.replaceFirst(
        '"name": "You", "cash": "20000.00"',
        '"name": "You", "cash": "50000000.00"',
      ),
      national: loadCountryTable(
        _euro.replaceFirst('"capacity": "3"', '"capacity": "0.2"'),
        _calibration,
      ),
    );
    final game = Simulation.newGame(content, seed: 1, citiesAsleep: true);
    final grocer = content.strategies.firstWhere((s) => s.key == 'balanced');
    final france = content.countries.firstWhere((c) => c.key == 'fr').id;
    game
      ..submit(
        InjectCapital(
          content.player,
          company: const CompanyId(0),
          amount: Money.parse('5000000.00'),
        ),
      )
      ..submit(
        OpenNational(
          content.player,
          company: const CompanyId(0),
          country: france,
          region: 0,
          format: grocer.format,
          strategy: grocer.id,
          count: 5,
        ),
      );
    expect(game.step().rejections, isEmpty);
    final country = game.world.national!.countries.firstWhere(
      (c) => c.def.key == 'fr',
    );
    final block = country.blocks.single;
    for (var day = 0; day < 70; day++) {
      game.step();
    }
    expect(block.regions[0].trading, 5);
    final most = block.perStore
        .times(country.priceIndex)
        .times(Fx.parse('0.2'))
        .timesInt(5);
    final sold = block.months.last.sales.timesInt(12);
    expect(sold > Money.zero, isTrue);
    expect(sold <= most + Money.parse('1.00'), isTrue);
  });
}
