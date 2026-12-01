import 'dart:io';

import 'package:engine/engine.dart';
import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_test/flutter_test.dart';
import 'package:market_game/src/controller.dart';
import 'package:market_game/src/mail.dart';
import 'package:market_game/src/screens/startups.dart';
import 'package:market_game/src/widgets.dart';

import 'support.dart';

/// The prototype with the countries and the stock market, its text changed
/// by [edits].
ContentDb _contentWith([List<(String, String)> edits = const []]) {
  var json = File('../content/scenarios/prototype.json').readAsStringSync();
  for (final (from, to) in edits) {
    json = json.replaceFirst(from, to);
  }
  return loadScenario(
    json,
    national: loadCountryTable(
      File('../content/countries/euro.json').readAsStringSync(),
      File('../content/countries/calibration.json').readAsStringSync(),
    ),
    stocks: File('../content/stocks/companies.json').readAsStringSync(),
  );
}

final _content = _contentWith();

/// A holding start stepped on until a start-up, short of cash, opens a
/// round.
SimulationController _raising() {
  final simulation = Simulation.newGame(
    _content,
    seed: 1,
    start: const GameStart.holding('Bebedou'),
    citiesAsleep: true,
  );
  while (!simulation.world.softwareMarket!.rivals.any(
    (rival) => rival.venture != null,
  )) {
    simulation.step();
  }
  final rival = simulation.world.softwareMarket!.rivals.lastWhere(
    (rival) => rival.venture != null,
  );
  rival.venture!.cash = const Money(100);
  do {
    simulation.step();
  } while (!simulation.today.isFirstOfMonth);
  simulation.step();
  expect(rival.venture!.round, isNotNull);
  return SimulationController(_content, simulation);
}

/// [widget] in a scroll view, as a page within a tab shows it.
Future<void> _pumpPage(
  WidgetTester tester,
  SimulationController game,
  Widget widget,
) async {
  usePhone(tester);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: GameScope(
          controller: game,
          child: SubPages(
            open: (_) {},
            child: ListView(children: [widget]),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

StartupView _raisingStartup(SimulationController game) => game
    .view
    .softwareMarket!
    .startups
    .firstWhere((startup) => startup.round != null);

void main() {
  testWidgets('the Market tab lists the start-ups raising', (tester) async {
    final game = _raising();
    final startup = _raisingStartup(game);
    await _pumpPage(tester, game, const StartupsSection());
    expect(find.textContaining('Start-ups raising'), findsOneWidget);
    expect(find.text(startup.name), findsOneWidget);
    expect(find.text('All start-ups'), findsOneWidget);
  });

  testWidgets('the term sheet puts the round first, then the team, the '
      'product, the finances and the shareholders', (tester) async {
    final game = _raising();
    final startup = _raisingStartup(game);
    await _pumpPage(tester, game, StartupPage(id: startup.id));
    for (final label in [
      'The round',
      'Post-money valuation',
      'Team · ${startup.team.length}',
      'Product',
      'Built a month, lately',
      'Finances',
      'Shareholders',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await scrollTo(tester, find.text('Invest'));
    expect(find.text('Invest'), findsOneWidget);
  });

  testWidgets('investing in a round places the order', (tester) async {
    final game = _raising();
    final startup = _raisingStartup(game);
    await _pumpPage(tester, game, InvestPage(id: startup.id));
    await tester.enterText(find.byType(TextField), '1000');
    await tester.pumpAndSettle();
    await scrollTo(tester, find.widgetWithText(FilledButton, 'Invest'));
    await tester.tap(find.widgetWithText(FilledButton, 'Invest'));
    await tester.pumpAndSettle();
    final order = game.pending.whereType<InvestInStartup>().single;
    expect(order.rival, startup.id);
    expect(order.money, Money.parse('1000.00'));
  });

  test("a rival's licence request comes to the desk with its answers", () {
    final content = _contentWith([('"chance": "0.10"', '"chance": "1"')]);
    final simulation = Simulation.newGame(
      content,
      seed: 1,
      start: const GameStart.holding('Bebedou'),
      citiesAsleep: true,
    );
    final player = simulation.world.player;
    simulation.submit(
      StartSoftware(
        player,
        name: 'Tessel',
        country: content.countries.first.id,
        capital: simulation.observe(player).cash,
      ),
    );
    simulation.step();
    final software = simulation.world.software.single;
    final standard =
        simulation.world.softwareMarket!.fields[software.field].standard;
    software
      ..status = SoftwareStatus.selling
      ..launchedOn = simulation.today
      ..customers = 1000;
    software.current
      ..status = IpStatus.inUse
      ..launchedOn = simulation.today
      ..level = standard + Fx.parse('0.30');
    do {
      simulation.step();
    } while (!simulation.today.isFirstOfMonth);
    simulation.step();
    final game = SimulationController(content, simulation);
    final letter = mailOf(
      game,
    ).firstWhere((mail) => mail.key.startsWith('licence '));
    expect(letter.subject, contains('requests a licence'));
    expect(
      letter.answers.map((answer) => answer.command).whereType<AnswerLicence>(),
      hasLength(2),
    );
  });
}
