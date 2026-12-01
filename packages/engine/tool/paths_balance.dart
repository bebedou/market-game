// Whether every way of starting plays: a holding start in the game as the
// app makes it (the countries, the stock market, the cities asleep), one
// path played by a sensible owner for some years. Prints a line a year:
// net worth, and in money of the start (deflated by the price index), the
// holding's cash, and what the player runs.
//
//   dart run tool/paths_balance.dart --path shop:grocery --seed 1
//       [--years 20] [--cash 65000]
//   dart run tool/paths_balance.dart --summary <folder of outputs>
//
// Paths, each the owner's opening and then hands off:
// * shop:<format>[:large]: the first shop at the vacant site that repays
//   soonest, as a company of its own with all the cash but a little; the
//   best manager runs it and the best CEO grows the company, keeping its
//   profit and borrowing, opening across countries as they judge.
// * hands:<format>: the same shop run by the owner as an AI owner would,
//   opening more as they pay, with no CEO.
// * factory:<kind>: a workshop of that kind in France, borrowing what the
//   cash doesn't cover, serving independents in France at 10% off, the best
//   CEO bidding and growing.
// * software:<field>: a software company with all the cash but a little,
//   the best CEO growing it fast: hiring, pricing, raising rounds.
// * index: every exchange's index bought equally, again each January with
//   what dividends brought.
// * value: each January, everything sold and the twenty cheapest shares by
//   price to earnings bought equally.
// * startups: the holding puts 15% of its cash into the seed round of every
//   start-up whose team has built at least twice the standard's rise.
// * idle: nothing.
import 'dart:io';

import 'package:engine/engine.dart';
import 'package:engine/src/neighbourhoods/neighbourhood_generator.dart'
    show withCitiesAsleep;

void main(List<String> args) {
  String option(String name, String fallback) =>
      args.contains(name) ? args[args.indexOf(name) + 1] : fallback;
  if (args.contains('--summary')) {
    _summary(Directory(option('--summary', '.')));
    return;
  }
  final path = option('--path', 'idle');
  final seed = int.parse(option('--seed', '1'));
  final years = int.parse(option('--years', '20'));
  final detailFrom = args.contains('--detail-from')
      ? int.parse(option('--detail-from', '1'))
      : null;
  final cash = args.contains('--cash')
      ? Money.parse('${option('--cash', '65000')}.00')
      : null;
  final root = Platform.script.resolve('../../../content/');
  String read(String file) =>
      File(root.resolve(file).toFilePath()).readAsStringSync();
  final loaded = loadScenario(
    read('scenarios/prototype.json'),
    national: loadCountryTable(
      read('countries/euro.json'),
      read('countries/calibration.json'),
    ),
    stocks: read('stocks/companies.json'),
  );
  final owner = _Switch();
  final player = loaded.player;
  final start = GameStart.holding('Holding', cash: cash);
  // The AI owners of the game as it plays, with the cities asleep.
  final (asleep, _) = withCitiesAsleep(loaded, start: start);
  final game = Simulation.newGame(
    loaded,
    seed: seed,
    start: start,
    citiesAsleep: true,
    policies: {...standardPolicies(asleep), player: owner},
  );
  // The game's own content: with the cities asleep, its sites and markets
  // are its own.
  final content = game.content;
  final parts = path.split(':');
  final kind = parts.first;
  final key = parts.length > 1 ? parts[1] : '';
  final large = parts.length > 2 && parts[2] == 'large';
  final startPrices = game.world.macro.priceIndex;
  final bestCeo = content.directors!.grades.last.id;
  final bestManager = content.managers.grades.last.id;
  final balanced = content.strategies.firstWhere((s) => s.key == 'balanced');
  var problem = '';

  void hireCeo(
    CompanyId company,
    StrategyDef strategy,
    Growth growth, {
    Map<String, Goal> goals = const {},
  }) {
    game.submit(
      HireDirector(
        player,
        company: company,
        grade: bestCeo,
        strategy: strategy.id,
        managerGrade: bestManager,
        growth: growth,
        payout: false,
        borrows: true,
        nationalAuto: true,
        goals: goals,
      ),
    );
    final result = game.step();
    if (result.rejections.isNotEmpty) {
      problem += ' ceo:${result.rejections.first.reason.key}';
    }
  }

  // The opening.
  switch (kind) {
    case 'shop' || 'hands':
      final format = content.formats.firstWhere((f) => f.key == key);
      final strategies = [
        for (final s in content.strategies)
          if (s.format == format.id) s,
      ];
      final strategy =
          strategies
              .where((s) => s.key == 'balanced' || s.key == key)
              .firstOrNull ??
          (strategies.isEmpty ? balanced : strategies.first);
      game.step();
      var view = game.observe(player);
      final judge = EntrepreneurPolicy(strategy);
      SiteDef? best;
      var bestArea = 0;
      var bestPayback = 1 << 30;
      for (final id in view.vacantSites) {
        final site = content.sites[id.index];
        final area = site
            .openingAreas(format)
            .where((area) => format.isLargeAt(area) == large)
            .firstOrNull;
        if (area == null) continue;
        final payback = judge.paybackMonths(view, content, site) ?? 1 << 29;
        if (best == null || payback < bestPayback) {
          best = site;
          bestArea = area;
          bestPayback = payback;
        }
      }
      if (best == null) {
        problem = 'no site';
        break;
      }
      final capital = view.cash - Money.parse('1000.00');
      game.submit(
        OpenStore(
          player,
          site: best.id,
          name: format.name,
          format: format.id,
          capital: capital,
          area: bestArea,
        ),
      );
      var opening = game.step();
      if (opening.rejections.isNotEmpty) {
        // Short of cash: borrow towards the fit-out, as the app offers.
        game.submit(
          OpenStore(
            player,
            site: best.id,
            name: format.name,
            format: format.id,
            capital: capital,
            area: bestArea,
            borrow: Money.parse('100000.00'),
            termMonths: 84,
          ),
        );
        opening = game.step();
      }
      if (opening.rejections.isNotEmpty) {
        problem = 'open:${opening.rejections.first.reason.key}';
        break;
      }
      final store = game.world.stores.last;
      if (kind == 'hands') {
        owner.policy = ownerPolicy(strategy);
      } else {
        game.submit(
          HireManager(
            player,
            store: store.id,
            grade: bestManager,
            strategy: strategy.id,
            duties: List.filled(ManagerDuty.values.length, true),
          ),
        );
        game.step();
        hireCeo(store.company, strategy, Growth.open);
      }
    case 'factory':
      final factories = content.factories!;
      final factoryKind = factories.kinds.firstWhere((k) => k.key == key);
      final france = content.countries.firstWhere((c) => c.key == 'fr').id;
      final serves = [
        for (final country in content.countries) country.key == 'fr',
      ];
      final cost = factories.sized(factoryKind.id, 0).buildCost;
      final have = game.observe(player).cash - Money.parse('5000.00');
      final short = cost + cost.times(Fx.parse('0.5')) - have;
      game.submit(
        BuildFactory(
          player,
          kind: factoryKind.id,
          country: france,
          name: factoryKind.name,
          capital: have,
          borrow: short > Money.zero ? short : Money.zero,
          termMonths: short > Money.zero ? content.finance.maxTermMonths : 0,
          shifts: 1,
          serves: serves,
        ),
      );
      final built = game.step();
      if (built.rejections.isNotEmpty) {
        problem = 'build:${built.rejections.first.reason.key}';
        break;
      }
      final factory = game.world.factories.last;
      game.submit(
        SetFactoryTerms(
          player,
          factory: factory.id,
          serves: serves,
          rivalDiscount: Fx.parse('0.10'),
        ),
      );
      game.step();
      hireCeo(factory.company, balanced, Growth.open);
    case 'software':
      final field = content.software!.fields.indexWhere((f) => f.id == key);
      game.submit(
        StartSoftware(
          player,
          name: 'Tessel',
          country: content.countries.first.id,
          capital: game.observe(player).cash - Money.parse('1000.00'),
          field: field,
        ),
      );
      final started = game.step();
      if (started.rejections.isNotEmpty) {
        problem = 'start:${started.rejections.first.reason.key}';
        break;
      }
      hireCeo(
        game.world.software.last.company,
        balanced,
        Growth.buy,
        goals: {softwareBusiness: Goal.growFast},
      );
    case 'index' || 'value' || 'startups' || 'idle':
      break;
    default:
      throw ArgumentError('unknown path $path');
  }

  final invested = <int>{};
  final end = Day(game.today.number + years * 365);
  var year = 0;
  var nextYear = Day(game.today.number + 365);
  while (game.today < end) {
    final view = game.observe(player);
    final january = game.today.isFirstOfMonth && game.today.date.month == 1;
    if (kind == 'index' && (year == 0 && game.today.number < 3 || january)) {
      _buyIndex(game, view);
    }
    if (kind == 'value' && (year == 0 && game.today.number < 3 || january)) {
      _buyValue(game, view);
    }
    if (kind == 'startups') {
      for (final startup
          in view.softwareMarket?.startups ?? const <StartupView>[]) {
        final round = startup.round;
        if (round == null ||
            round.series != 0 ||
            startup.end != null ||
            !invested.add(startup.id.index) ||
            startup.built.raw < startup.rise.raw * 2) {
          continue;
        }
        var money = view.cash.times(Fx.parse('0.15'));
        if (money > round.left) money = round.left;
        if (money > Money.zero) {
          game.submit(InvestInStartup(player, rival: startup.id, money: money));
        }
      }
    }
    final stepped = game.step();
    // With --detail-from, a line a month from that year on: each company
    // of the player's, its cash, debt, bills, the regime, and the month's
    // events about it.
    if (detailFrom != null && year + 1 >= detailFrom) {
      for (final event in stepped.events) {
        if (event is CompanyLiquidated) {
          stdout.writeln('  ${game.today} liquidated: ${event.company.index}');
        }
      }
      if (game.today.isFirstOfMonth) {
        for (final company in game.world.companies) {
          if (company.owner != player || !company.isActive) continue;
          final debt = game.world.loans
              .where((loan) => loan.company == company.id)
              .fold(Money.zero, (sum, loan) => sum + loan.outstanding);
          final bills = company.payables.fold(
            Money.zero,
            (sum, payable) => sum + payable.amount,
          );
          final reports = game.reports(company.id, ReportPeriod.month);
          final seen = game
              .observe(player)
              .companies
              .firstWhere((c) => c.id == company.id);
          final last = reports.length > 1 ? reports[reports.length - 2] : null;
          stdout.writeln(
            '  ${game.today} company ${company.id.index}: cash '
            '${company.accounts[AccountKind.cash].cents ~/ 100}, debt '
            '${debt.cents ~/ 100}, bills ${bills.cents ~/ 100}, month profit '
            '${(last?.profit ?? Money.zero).cents ~/ 100}, tax kept '
            '${seen.taxAccrued.cents ~/ 100}, worth '
            '${seen.worth.cents ~/ 100}, regime '
            '${game.content.macro.regimes[game.world.macro.regime.index].key}',
          );
        }
        if (args.contains('--blocks')) {
          for (final country
              in game.world.national?.countries ?? const <CountryState>[]) {
            for (final block in country.blocks) {
              if (game.world.companies[block.company].owner != player) continue;
              final last = block.months.lastOrNull;
              final rivals = [
                for (final chain in country.chains)
                  if (chain.def.trade == block.trade) chain,
              ];
              final trading = rivals.where((c) => c.isTrading);
              final rivalSales = trading.fold(
                0,
                (sum, c) => sum + (c.months.lastOrNull?.sales.cents ?? 0),
              );
              stdout.writeln(
                '    ${country.def.key} trade ${block.trade}: ${block.stores} '
                'shops, sales ${(last?.sales.cents ?? 0) ~/ 100}, profit '
                '${(last?.profit.cents ?? 0) ~/ 100}; rivals '
                '${trading.length}/${rivals.length} trading, '
                '${trading.fold(0, (sum, c) => sum + c.stores)} shops, sales '
                '${rivalSales ~/ 100}, market '
                '${(country.tradeMonths[block.trade].lastOrNull?.market.cents ?? 0) ~/ 100}',
              );
            }
          }
        }
        final holding = game.observe(player);
        stdout.writeln(
          '  ${game.today} holding: cash ${holding.cash.cents ~/ 100}, '
          'shares ${holding.portfolio.cents ~/ 100}, start-ups '
          '${holding.ventures.cents ~/ 100}',
        );
      }
    }
    if (!(game.today < nextYear)) {
      year++;
      nextYear = Day(nextYear.number + 365);
      final now = game.observe(player);
      final worth = _netWorth(now);
      final prices = game.world.macro.priceIndex;
      final real = Money(
        worth.cents * startPrices.raw ~/ (prices.raw == 0 ? 1 : prices.raw),
      );
      var shops = 0;
      for (final company in now.companies) {
        shops += company.stores.length;
      }
      for (final country in now.national) {
        for (final block in country.blocks) {
          if (now.companies.any((c) => c.id.index == block.company)) {
            shops += block.stores;
          }
        }
      }
      final software = [
        for (final company in now.companies)
          if (company.software case final s? when s.running) s,
      ];
      // With --blocks, each chain of the player's run by formula: its
      // shops and its latest month's sales and costs.
      if (args.contains('--blocks')) {
        for (final country in now.national) {
          for (final block in country.blocks) {
            if (!now.companies.any((c) => c.id.index == block.company)) {
              continue;
            }
            final m = block.months.lastOrNull;
            if (m == null || m.sales <= Money.zero) continue;
            String pc(Money part) =>
                (part.cents * 1000 ~/ m.sales.cents / 10).toStringAsFixed(1);
            stdout.writeln(
              '  ${country.def.key} trade ${block.trade}: ${block.stores} '
              'shops, sales ${m.sales.cents ~/ 100}, goods ${pc(m.goods)}%, '
              'staff ${pc(m.staff)}%, premises ${pc(m.premises)}%, '
              'marketing ${pc(m.marketing)}%, margin '
              '${pc(m.sales - m.goods - m.staff - m.premises - m.marketing)}%, '
              'discount ${block.discount}',
            );
          }
        }
      }
      stdout.writeln(
        [
          path,
          seed,
          year,
          game.today.date.year,
          worth.cents ~/ 100,
          real.cents ~/ 100,
          now.cash.cents ~/ 100,
          shops,
          now.companies.expand((c) => c.factories).length,
          software.fold(0, (sum, s) => sum + s.revenue.cents ~/ 100) * 12,
          problem.isEmpty ? '-' : problem.trim(),
        ].join(','),
      );
    }
  }
}

/// Plays the player's seat with [policy] when set, else does nothing.
final class _Switch implements Policy {
  Policy? policy;

  @override
  List<Command> decide(Observation view, ContentDb content) =>
      policy?.decide(view, content) ?? const [];
}

/// The holding's net worth as the app counts it.
Money _netWorth(Observation view) {
  var worth = view.cash + view.portfolio + view.ventures;
  for (final company in view.companies) {
    if (view.listedCompanies.contains(company.id) || company.parent != null) {
      continue;
    }
    worth += company.worth.times(company.software?.stake ?? Fx.one);
  }
  for (final loan in view.stocks?.loans ?? const <ShareLoanView>[]) {
    worth -= loan.outstanding;
  }
  return worth;
}

/// Spreads the holding's cash, less a little, over every exchange's index.
void _buyIndex(Simulation game, Observation view) {
  final stocks = view.stocks;
  if (stocks == null) return;
  final spare = view.cash - Money.parse('1000.00');
  if (spare <= Money.zero) return;
  final each = Money(spare.cents ~/ stocks.exchanges.length);
  for (final exchange in stocks.exchanges) {
    // A little under, for the broker's fee.
    final units = each.cents * 98 ~/ 100 ~/ exchange.level.cents;
    if (units > 0) {
      game.submit(
        BuyShares(
          game.world.player,
          of: exchange.index,
          units: units,
          index: true,
        ),
      );
    }
  }
}

/// Sells every share held and buys the twenty cheapest by price to
/// earnings, equally.
void _buyValue(Simulation game, Observation view) {
  final stocks = view.stocks;
  if (stocks == null) return;
  final player = game.world.player;
  var cash = view.cash;
  for (final holding in stocks.holdings) {
    if (holding.owner != holdingOwner || holding.units <= 0) continue;
    game.submit(
      SellShares(
        player,
        of: holding.of,
        units: holding.units,
        index: holding.index,
      ),
    );
    final price = holding.index
        ? stocks.exchanges[holding.of].level
        : stocks.stocks[holding.of].price;
    cash += price.timesInt(holding.units);
  }
  final cheap =
      [
        for (final stock in stocks.stocks)
          if (stock.listed && stock.yearProfit > Money.zero && stock.shares > 0)
            stock,
      ]..sort((a, b) {
        double pe(StockView s) => s.price.cents * s.shares / s.yearProfit.cents;
        return pe(a).compareTo(pe(b));
      });
  final picks = cheap.take(20).toList();
  if (picks.isEmpty) return;
  final each = Money((cash - Money.parse('1000.00')).cents ~/ picks.length);
  for (final stock in picks) {
    final units = each.cents * 97 ~/ 100 ~/ stock.price.cents;
    if (units > 0) {
      game.submit(BuyShares(player, of: stock.index, units: units));
    }
  }
}

/// Reads the outputs in [folder] and prints, per path, net worth in the
/// start's money at years 1, 5, 10, 15 and 20: the median over seeds, the
/// lowest and highest, and the yearly growth from the start to the end.
void _summary(Directory folder) {
  final rows = <String, Map<int, Map<int, int>>>{};
  final problems = <String, Set<String>>{};
  for (final file in folder.listSync().whereType<File>()) {
    for (final line in file.readAsLinesSync()) {
      final cells = line.split(',');
      if (cells.length < 11) continue;
      final year = int.tryParse(cells[2]);
      final seed = int.tryParse(cells[1]);
      final real = int.tryParse(cells[5]);
      if (year == null || seed == null || real == null) continue;
      final name = file.uri.pathSegments.last.split('__').first;
      (rows[name] ??= {})[year] ??= {};
      rows[name]![year]![seed] = real;
      if (cells[10] != '-') (problems[name] ??= {}).add(cells[10]);
    }
  }
  String m(int euros) {
    final abs = euros.abs();
    final sign = euros < 0 ? '-' : '';
    if (abs >= 1000000000) return '$sign${(abs / 1e9).toStringAsFixed(1)}bn';
    if (abs >= 1000000) return '$sign${(abs / 1e6).toStringAsFixed(1)}m';
    return '$sign${(abs / 1e3).toStringAsFixed(0)}k';
  }

  final names = rows.keys.toList()..sort();
  stdout.writeln('path: median (lowest-highest) in the start\'s money');
  for (final name in names) {
    final byYear = rows[name]!;
    final cells = <String>[];
    for (final year in [1, 5, 10, 15, 20]) {
      final values = byYear[year]?.values.toList();
      if (values == null || values.isEmpty) {
        cells.add('y$year -');
        continue;
      }
      values.sort();
      cells.add(
        'y$year ${m(values[values.length ~/ 2])} '
        '(${m(values.first)}-${m(values.last)})',
      );
    }
    stdout.writeln(
      '$name: ${cells.join('  ')}'
      '${problems[name] == null ? '' : '  !${problems[name]!.join(' ')}'}',
    );
  }
}
