// Fills in the market caps and share counts content/stocks/companies.json
// leaves to the game: those of its own companies (chains, software rivals,
// rival producers), at what their books are worth when a game starts. The
// rest of the file is left as it is.
//
//   dart run tool/stock_caps.dart [--all] [--formula]
//
// With --all, the game's own companies are set again even where the file
// already gives a cap. With --formula, the companies by formula are priced
// again too: at what the game says they are worth as it starts, before
// each game draws their prospects, give or take what investors make of
// them (e to a normal draw of 0.15, from a fixed seed, as
// build_companies.py spreads them). Their share counts are kept.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:engine/engine.dart';
import 'package:engine/src/systems/national.dart' show currentNational;
import 'package:engine/src/systems/stocks.dart' show listingOf, stockWorth;

void main(List<String> args) {
  final all = args.contains('--all');
  final formula = args.contains('--formula');
  final root = Directory.current.uri.resolve('../../content/');
  String read(String path) =>
      File(root.resolve(path).toFilePath()).readAsStringSync();
  final path = root.resolve('stocks/companies.json').toFilePath();
  final text = File(path).readAsStringSync();
  final table = jsonDecode(text) as Map<String, Object?>;
  final companies = (table['companies']! as List).cast<Map<String, Object?>>();
  if (all) {
    for (final company in companies) {
      if (_ownBooks(company)) {
        company
          ..['cap'] = null
          ..['shares'] = null;
      }
    }
  }
  final content = loadScenario(
    read('scenarios/prototype.json'),
    national: loadCountryTable(
      read('countries/euro.json'),
      read('countries/calibration.json'),
    ),
    stocks: jsonEncode(table),
  );
  final game = Simulation.newGame(
    content,
    seed: 1,
    start: const GameStart.holding('Holding'),
    citiesAsleep: true,
  );
  final view = game.observe(game.world.player).stocks!;
  var priced = 0;
  if (formula) {
    final world = game.world;
    final def = content.stocks!;
    final market = world.stocks!;
    final economy = currentNational(world, content);
    final rng = math.Random(2022);
    double normal() {
      // Box and Muller's way from two uniform draws.
      final u = 1 - rng.nextDouble();
      return math.sqrt(-2 * math.log(u)) *
          math.cos(2 * math.pi * rng.nextDouble());
    }

    for (final (i, company) in companies.indexed) {
      if (_ownBooks(company)) continue;
      final stock = market.stocks[i]..trend = Fx.zero;
      final listing = listingOf(def, market, i);
      final worth = stockWorth(world, content, def, listing, stock, economy);
      final cap = worth.cents / 100 * math.exp(0.15 * normal());
      // To the nearest 100,000 euros, as the builder rounds them.
      company['cap'] = '${(cap / 100000).round() * 100000}';
      priced++;
    }
  }
  var filled = 0;
  for (final (i, company) in companies.indexed) {
    if (company['cap'] != null) continue;
    final stock = view.stocks[i];
    // To the nearest 100,000 euros.
    final euros = (stock.cap.cents + 5000000) ~/ 10000000 * 100000;
    company
      ..['cap'] = '$euros'
      ..['shares'] = stock.shares;
    filled++;
  }
  File(
    path,
  ).writeAsStringSync('${const JsonEncoder.withIndent(' ').convert(table)}\n');
  stdout.writeln('Filled in $filled caps; priced $priced by formula again.');
}

bool _ownBooks(Map<String, Object?> company) =>
    company['chain'] != null ||
    company['software'] != null ||
    company['producer'] != null;
