import 'dart:io';

import 'package:engine/engine.dart';
// A candidate's status, to hire a salesperson.
import 'package:engine/src/state/talent.dart' show KeyStatus;
import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_test/flutter_test.dart';
import 'package:market_game/src/controller.dart';
import 'package:market_game/src/screens/sales_desk_software.dart';
import 'package:market_game/src/screens/software.dart';
import 'package:market_game/src/widgets.dart';

import 'support.dart';

/// The prototype with the countries and the stock market, whose listed
/// companies buy business software.
final _content = loadScenario(
  File('../content/scenarios/prototype.json').readAsStringSync(),
  national: loadCountryTable(
    File('../content/countries/euro.json').readAsStringSync(),
    File('../content/countries/calibration.json').readAsStringSync(),
  ),
  stocks: File('../content/stocks/companies.json').readAsStringSync(),
);

/// A holding that founds banking software, its first version on sale well
/// ahead of the standard, with a salesperson, on the first of a month when
/// tenders open.
SimulationController _vendor() {
  final simulation = Simulation.newGame(
    _content,
    seed: 1,
    start: const GameStart.holding('Bebedou'),
    citiesAsleep: true,
  );
  final player = simulation.world.player;
  final banking = _content.software!.fields.indexWhere(
    (field) => field.id == 'banking',
  );
  simulation.submit(
    StartSoftware(
      player,
      name: 'Tessel',
      country: _content.countries.first.id,
      capital: simulation.observe(player).cash,
      field: banking,
    ),
  );
  simulation.step();
  final software = simulation.world.software.single;
  final market = simulation.world.softwareMarket!;
  software
    ..status = SoftwareStatus.selling
    ..launchedOn = simulation.today;
  software.current
    ..status = IpStatus.inUse
    ..launchedOn = simulation.today
    ..level = market.fields[banking].standard + Fx.parse('0.20');
  final person = simulation.world.keyPeople.firstWhere(
    (p) =>
        p.forSoftware &&
        p.status == KeyStatus.candidate &&
        p.role == KeyRole.sales,
  );
  simulation.submit(
    HireSoftwarePerson(player, software: software.id, person: person.id),
  );
  do {
    simulation.step();
  } while (!simulation.today.isFirstOfMonth);
  simulation.step();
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

void main() {
  testWidgets("business software's page opens a sales desk, not "
      'customers and price', (tester) async {
    final game = _vendor();
    final software = game.mySoftware.single.$2;
    expect(software.business, isTrue);
    await _pumpPage(tester, game, SoftwarePage(id: software.id));
    expect(find.widgetWithText(IndexRow, 'Sales desk'), findsOneWidget);
    expect(find.widgetWithText(IndexRow, 'Customers and price'), findsNothing);
  });

  testWidgets('the sales desk shows the figures, the open tenders with a '
      'way to bid, contracts and results', (tester) async {
    final game = _vendor();
    final software = game.mySoftware.single.$2;
    expect(software.tenders, isNotEmpty);
    await _pumpPage(tester, game, SoftwareSalesDesk(id: software.id));
    for (final label in [
      'Contracted revenue, a year',
      'Tenders in progress',
      'References, a year',
      'Open tenders',
      'Recent results',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Bid'), findsWidgets);
  });

  testWidgets('the bid page weighs the tender against the product and '
      'places a bid', (tester) async {
    final game = _vendor();
    final software = game.mySoftware.single.$2;
    final tender = software.tenders.firstWhere(
      (t) => t.references == Money.zero,
    );
    await _pumpPage(
      tester,
      game,
      SoftwareBidPage(id: software.id, tender: tender.number),
    );
    expect(find.text('The tender'), findsOneWidget);
    expect(find.text('Minimum level'), findsOneWidget);
    expect(find.text('Contract value, a year'), findsOneWidget);
    await scrollTo(tester, find.text('Place the bid'));
    await tester.tap(find.text('Place the bid'));
    await tester.pumpAndSettle();
    expect(
      game.pending.whereType<BidSoftwareTender>().single.tender,
      tender.number,
    );
  });
}
