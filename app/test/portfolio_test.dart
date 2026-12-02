import 'dart:io';

import 'package:engine/engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:market_game/src/controller.dart';
import 'package:market_game/src/fundamentals.dart';
import 'package:market_game/src/portfolio_metrics.dart';
import 'package:market_game/src/visuals.dart';
import 'package:market_game/src/widgets.dart';

import 'support.dart';

/// The prototype with the stock market.
final _content = loadScenario(
  File('../content/scenarios/prototype.json').readAsStringSync(),
  national: loadCountryTable(
    File('../content/countries/euro.json').readAsStringSync(),
    File('../content/countries/calibration.json').readAsStringSync(),
  ),
  stocks: File('../content/stocks/companies.json').readAsStringSync(),
);

/// A month's record in euros, its growth and benchmark as plain ratios.
PortfolioRecordView _record(
  int year,
  int month,
  int day, {
  required int value,
  required double growth,
  double index = 1,
  int paidIn = 0,
  int takenOut = 0,
  int dividends = 0,
}) => (
  day: Day.fromDate(year, month, day),
  value: Money(value * 100),
  paidIn: Money(paidIn * 100),
  takenOut: Money(takenOut * 100),
  dividends: Money(dividends * 100),
  growth: (growth * growthUnit).round(),
  indices: [(index * growthUnit).round()],
);

PortfolioView _portfolio(List<PortfolioRecordView> records) => (
  records: records.sublist(0, records.length - 1),
  now: records.last,
  realised: Money.zero,
  benchmark: 0,
);

void main() {
  group('portfolio metrics', () {
    test('are null before a share is held', () {
      expect(
        portfolioMetrics((
          records: const [],
          now: _record(2025, 1, 1, value: 0, growth: 1),
          realised: Money.zero,
          benchmark: 0,
        )),
        isNull,
      );
    });

    test('over a few months, are the period\'s own', () {
      final m = portfolioMetrics(
        _portfolio([
          _record(2025, 1, 31, value: 1000, growth: 1),
          _record(2025, 3, 31, value: 1050, growth: 1.05, index: 1.02),
        ]),
      )!;
      expect(m.annualised, isFalse);
      expect(m.twr, closeTo(0.05, 1e-9));
      expect(m.twrAnnual, closeTo(0.05, 1e-9));
      // No flow but the start: what it gained over the period.
      expect(m.irr, closeTo(0.05, 1e-6));
      expect(m.index, closeTo(0.02, 1e-9));
      expect(m.netInvested, Money(100000));
      expect([for (final y in m.years) y.year], [2025]);
    });

    test('the time-weighted return ignores money added at the top; the '
        'money-weighted one does not', () {
      // It doubles, a thousand more goes in, then it halves: the shares
      // chosen are back where they began, the investor's money is not.
      final m = portfolioMetrics(
        _portfolio([
          _record(2024, 12, 31, value: 1000, growth: 1),
          _record(2025, 6, 30, value: 2000, growth: 2),
          _record(2025, 7, 31, value: 3000, growth: 2, paidIn: 1000),
          _record(2025, 12, 31, value: 1500, growth: 1, index: 1.08),
        ]),
      )!;
      expect(m.annualised, isTrue);
      expect(m.twr, closeTo(0, 1e-9));
      expect(m.twrAnnual, closeTo(0, 1e-9));
      expect(m.irr!, lessThan(-0.2));
      expect(m.netInvested, Money(200000));
      expect(m.indexAnnual, closeTo(0.08, 1e-3));
      expect(m.years, hasLength(1));
      expect(m.years.single.year, 2025);
      expect(m.years.single.twr, closeTo(0, 1e-9));
      // Lost 500 of the 2,000 put in.
      expect(m.years.single.result, Money(-50000));
    });

    test('dividends are summed in all, this year and the last twelve '
        'months; each calendar year has its own line, the latest first', () {
      final m = portfolioMetrics(
        _portfolio([
          _record(2024, 6, 30, value: 1000, growth: 1),
          _record(
            2024,
            12,
            31,
            value: 1100,
            growth: 1.12,
            index: 1.05,
            dividends: 20,
          ),
          _record(
            2025,
            12,
            31,
            value: 1210,
            growth: 1.12 * 1.13,
            index: 1.05 * 1.10,
            dividends: 30,
          ),
          _record(
            2026,
            3,
            31,
            value: 1300,
            growth: 1.12 * 1.13 * 1.08,
            index: 1.05 * 1.10 * 1.02,
            dividends: 10,
          ),
        ]),
      )!;
      expect(m.dividendsTotal, Money(6000));
      expect(m.dividendsYear, Money(1000));
      expect(m.dividendsTwelveMonths, Money(4000));
      expect([for (final y in m.years) y.year], [2026, 2025, 2024]);
      final [y2026, y2025, y2024] = m.years;
      expect(y2026.twr, closeTo(0.08, 1e-6));
      expect(y2025.twr, closeTo(0.13, 1e-6));
      expect(y2025.index, closeTo(0.10, 1e-6));
      expect(y2025.dividends, Money(3000));
      expect(y2025.result, Money(14000));
      expect(y2024.twr, closeTo(0.12, 1e-6));
      expect(y2024.index, closeTo(0.05, 1e-6));
      // Paid out as it went, it earned more than its worth's 16% a year.
      expect(m.irr!, greaterThan(0.162));
      expect(m.irr!, lessThan(0.22));
    });
  });

  group('a return as text', () {
    test('is signed, to one place, with a true minus', () {
      expect(returnPercent(0.1234), '+12.3%');
      expect(returnPercent(-0.05), '−5.0%');
      expect(returnPercent(0.00001), '0.0%');
      expect(returnPercent(null), '—');
    });
  });

  testWidgets('the Investments tab shows the return, and the statement '
      'each year beside the index', (tester) async {
    final game = SimulationController.newGame(
      _content,
      seed: 7,
      start: const GameStart.holding('Bebedou'),
    );
    final stock = game.view.stocks!.stocks.indexWhere((s) => s.listed);
    game.submit(BuyShares(game.player, of: stock, units: 1000));
    final start = game.view.today;
    // Past a year's end and a full year on.
    while (game.view.today.number < start.number + 400) {
      game.step();
    }
    final view = game.view.stocks!;
    final metrics = portfolioMetrics(view.portfolio)!;
    expect(metrics.annualised, isTrue);
    expect(metrics.years.length, greaterThanOrEqualTo(2));
    expect(metrics.dividendsTotal > Money.zero, isTrue);

    await pumpGame(tester, game);
    await tester.tap(find.text('Investments'));
    await tester.pumpAndSettle();
    expect(find.text('Market value'), findsOneWidget);
    expect(
      find.widgetWithText(Line, 'Time-weighted return, annualised'),
      findsOneWidget,
    );
    expect(find.text(returnPercent(metrics.twrAnnual)), findsOneWidget);

    await openIndex(tester, 'Portfolio statement');
    expect(find.text('Net capital invested'), findsOneWidget);
    expect(find.text('Time-weighted return (TWR)'), findsOneWidget);
    expect(find.text(returnPercent(metrics.twr)), findsWidgets);
    final index = view.exchanges[view.portfolio.benchmark!].indexName;
    await scrollTo(
      tester,
      find.text('Money-weighted return (IRR), annualised'),
    );
    expect(
      find.text('$index, dividends reinvested, annualised'),
      findsOneWidget,
    );
    await scrollTo(tester, find.text('Received, cumulative'));
    await scrollTo(tester, find.byType(RecordTable));
    for (final year in metrics.years) {
      expect(find.text('${year.year}'), findsOneWidget);
    }
    expect(find.text('Annual performance'), findsOneWidget);
    expect(find.byType(IndexRow), findsWidgets);
  });
}
