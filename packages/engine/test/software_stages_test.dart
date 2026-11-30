@TestOn('vm')
library;

import 'dart:io';

import 'package:engine/engine.dart';
import 'package:engine/src/accounting/ledger.dart';
import 'package:engine/src/state/entities.dart' show Company;
import 'package:engine/src/state/invariants.dart';
import 'package:engine/src/state/software.dart';
import 'package:engine/src/state/software_rules.dart';
import 'package:engine/src/state/talent.dart';
import 'package:test/test.dart';

import 'software_test.dart' show softwareContent, softwareJson, softwareSystems;
import 'support/fixtures.dart';

/// Fields, intellectual property, generations and stages, on the test
/// town's software market of [softwareContent]: one field, IPs that age
/// over a thousand years, a scale-up only past a billion a year.
final prototypeJson = File(
  '../../content/scenarios/prototype.json',
).readAsStringSync();

void main() {
  (Simulation, Software) started({ContentDb? content}) {
    final game = Simulation.newGame(
      content ?? softwareContent,
      seed: 1,
      systems: softwareSystems,
    );
    game.submit(
      StartSoftware(
        player,
        name: 'Tessel',
        country: softwareContent.countries.first.id,
        capital: Money.parse('50000.00'),
      ),
    );
    game.step();
    return (game, game.world.software.single);
  }

  void hire(Simulation game, Software software) {
    final person = game.world.keyPeople.firstWhere(
      (p) => p.forSoftware && p.status == KeyStatus.candidate,
    );
    game.submit(
      HireSoftwarePerson(player, software: software.id, person: person.id),
    );
    game.step();
  }

  void toNextMonth(Simulation game) {
    do {
      game.step();
    } while (!game.today.isFirstOfMonth);
    game.step();
  }

  Company companyOf(Simulation game, Software software) =>
      game.world.companies[software.company.index];

  group('fields', () {
    test('the prototype splits the consumer market into four fields, each '
        'with its rivals and everyone else', () {
      final content = loadScenario(prototypeJson);
      final def = content.software!;
      final market = initialSoftwareMarket(def, content.startDay);
      expect(
        [
          for (final field in def.fields)
            if (!field.business) field.id,
        ],
        ['productivity', 'games', 'media', 'finance'],
      );
      expect(market.customers, def.customers);
      for (var field = 0; field < def.fields.length; field++) {
        final inField = market.rivals.where((r) => r.field == field);
        expect(inField.where((r) => r.rest), hasLength(1));
        expect(
          inField.fold(0, (sum, r) => sum + r.customers),
          market.fields[field].customers,
        );
      }
      // The named rivals keep their share of the world.
      final halvren = market.rivals.firstWhere(
        (r) => r.name == 'Halvren Systems',
      );
      expect(def.fields[halvren.field].id, 'media');
      expect(halvren.customers, def.customers * 25 ~/ 100);
    });

    test('a product sells only in its own field', () {
      final (game, software) = started();
      final def = game.content.software!;
      software
        ..status = SoftwareStatus.selling
        ..customers = 1000;
      final reference = softwareReferencePrice(game.world, def, 0);
      final products = softwareProducts(game.world, def, 0, reference);
      expect(products.last.customers, 1000);
      expect(products.last.selling, isTrue);
    });
  });

  group('intellectual property', () {
    test('what the team costs while building goes onto the books as '
        'intellectual property', () {
      final (game, software) = started();
      hire(game, software);
      toNextMonth(game);
      final company = companyOf(game, software);
      expect(software.ipBook > Money.zero, isTrue);
      expect(company.accounts[AccountKind.intangibles], software.ipBook);
      expect(company.accounts[AccountKind.capitalised], -software.ipBook);
      expect(invariantViolations(game.world), isEmpty);
    });

    test('IP in use is amortised by twice its straight-line rate', () {
      final (game, software) = started();
      final ip = software.current
        ..status = IpStatus.inUse
        ..book = Money.parse('6000.00');
      software.status = SoftwareStatus.selling;
      final company = companyOf(game, software);
      Ledger(game.today).post(
        company,
        debit: AccountKind.intangibles,
        credit: AccountKind.capitalised,
        amount: ip.book,
        reason: EntryReason.ipDevelopment,
      );
      toNextMonth(game);
      // 6,000 over five years at twice the rate: 200 a month.
      expect(ip.book, Money.parse('5800.00'));
      expect(company.accounts[AccountKind.amortisation], Money.parse('200.00'));
      expect(invariantViolations(game.world), isEmpty);
    });

    test('a next generation starts under the IP in use and, once past '
        'it, replaces it, the old book written off', () {
      final (game, software) = started();
      hire(game, software);
      software
        ..status = SoftwareStatus.selling
        ..customers = 1000;
      software.current
        ..status = IpStatus.inUse
        ..launchedOn = game.today;
      final before = software.level;
      game.submit(
        StartGeneration(player, software: software.id, effort: Fx.one),
      );
      game.step();
      final next = software.next!;
      expect(next.generation, 2);
      expect(next.level, before - Fx.parse('0.05'));
      expect(software.effort, Fx.one);
      // All the team's work on it: it builds a point or three a month while
      // the one in use stands still.
      var months = 0;
      while (software.current.generation == 1 && months < 12) {
        toNextMonth(game);
        months++;
      }
      expect(software.current.generation, 2);
      expect(software.ips.first.status, IpStatus.retired);
      expect(software.ips.first.book, Money.zero);
      expect(software.effort, Fx.zero);
      expect(invariantViolations(game.world), isEmpty);
    });

    test('a generation can only start once the product sells, one at a '
        'time', () {
      final (game, software) = started();
      game.submit(
        StartGeneration(player, software: software.id, effort: Fx.one),
      );
      expect(game.step().rejections.single.reason.key, 'notSellingYet');
      software.status = SoftwareStatus.selling;
      software.current.status = IpStatus.inUse;
      game.submit(
        StartGeneration(
          player,
          software: software.id,
          effort: const Fx.raw(5000),
        ),
      );
      game.step();
      game.submit(
        StartGeneration(
          player,
          software: software.id,
          effort: const Fx.raw(5000),
        ),
      );
      expect(game.step().rejections.single.reason.key, 'generationBuilding');
    });

    test('an IP grows harder to build on as it ages', () {
      final def = softwareContent.software!;
      expect(ageFactor(def, 0, 0), Fx.one);
      expect(ageFactor(def, 0, 1000 * 365), Fx.fromInt(2));
      final young = softwareProgress(def, Fx.one, Fx.zero);
      final old = softwareProgress(
        def,
        Fx.one,
        Fx.zero,
        age: ageFactor(def, 0, 1000 * 365),
      );
      expect(old, Fx.raw(young.raw ~/ 2));
    });
  });

  group('stages', () {
    final def = softwareContent.software!;

    test('a start-up becomes a scale-up at its revenue threshold, and a '
        'scale-up a company after a year in profit at modest growth', () {
      final (game, software) = started();
      software
        ..status = SoftwareStatus.selling
        ..price = Money.parse('10.00')
        ..customers = 1000;
      expect(earnedStage(game.world, def, software), SoftwareStage.startUp);
      software.customers = 9000000;
      expect(earnedStage(game.world, def, software), SoftwareStage.scaleUp);
      software.stage = SoftwareStage.scaleUp;
      for (var month = 0; month < 12; month++) {
        software.record(
          SoftwareMonth(
            day: game.today,
            customers: 9000000,
            revenue: Money.parse('90000000.00'),
            lead: Fx.zero,
            bestRival: Fx.zero,
            profit: Money.parse('1000.00'),
          ),
        );
      }
      expect(earnedStage(game.world, def, software), SoftwareStage.company);
      // Growing fast, it stays a scale-up, unless listed.
      software.history.first = SoftwareMonth(
        day: game.today,
        customers: 1000000,
        revenue: Money.parse('10000000.00'),
        lead: Fx.zero,
        bestRival: Fx.zero,
        profit: Money.parse('1000.00'),
      );
      expect(earnedStage(game.world, def, software), SoftwareStage.scaleUp);
      expect(
        earnedStage(game.world, def, software, listed: true),
        SoftwareStage.company,
      );
    });

    test('rounds follow the stage: seed and Series A as a start-up, B to D '
        'as a scale-up, none as a company', () {
      final rules = loadScenario(prototypeJson).software!;
      final (_, software) = started();
      expect(nextRound(rules, software), (series: 0, share: Fx.parse('0.20')));
      void raised(int series) => software.rounds.add(
        FundingRound(
          day: software.founded,
          money: Money.zero,
          share: Fx.zero,
          value: Money.zero,
          series: series,
        ),
      );
      raised(0);
      expect(nextRound(rules, software)?.series, 1);
      raised(1);
      expect(nextRound(rules, software), isNull);
      software.stage = SoftwareStage.scaleUp;
      expect(nextRound(rules, software), (series: 2, share: Fx.parse('0.20')));
      software.rounds.clear();
      // A scale-up's first round is Series B.
      expect(nextRound(rules, software)?.series, 2);
      software.stage = SoftwareStage.company;
      expect(nextRound(rules, software), isNull);
    });

    test('a company is refused a round', () {
      final (game, software) = started();
      software.stage = SoftwareStage.company;
      game.submit(
        RaiseRound(player, software: software.id, share: Fx.parse('0.10')),
      );
      expect(game.step().rejections.single.reason.key, 'noRoundsAsCompany');
    });

    test("a company's valuation moves from its revenue to its profit over "
        'a year', () {
      final (game, software) = started();
      software
        ..status = SoftwareStatus.selling
        ..price = Money.parse('10.00')
        ..customers = 10000
        ..stage = SoftwareStage.scaleUp;
      for (var month = 0; month < 12; month++) {
        software.record(
          SoftwareMonth(
            day: game.today,
            customers: 10000,
            revenue: Money.parse('100000.00'),
            lead: Fx.zero,
            bestRival: Fx.zero,
            profit: Money.parse('50000.00'),
          ),
        );
      }
      final scaling = softwareWorth(game.world, game.content, def, software);
      // A year's revenue, 1.2m, at twice: 2.4m.
      expect(scaling.business, Money.parse('2400000.00'));
      software
        ..stage = SoftwareStage.company
        ..stageSince = game.today;
      final first = softwareWorth(game.world, game.content, def, software);
      expect(first.business, scaling.business);
      // A year on, a year's profit, 600,000, at ten: 6m.
      software.stageSince = Day(game.today.number - 400);
      final mature = softwareWorth(game.world, game.content, def, software);
      expect(mature.yearProfit, Money.parse('600000.00'));
      expect(mature.business, Money.parse('6000000.00'));
    });
  });

  test("a price under its field's draws more by half as much as it is "
      'cheaper', () {
    final def = loadScenario(prototypeJson).software!;
    final draw = softwarePriceDraw(
      def,
      Money.parse('7.00'),
      Money.parse('10.00'),
    );
    // 10 over 7 is 1.4286: half of the 0.4286 more.
    expect(draw.raw, closeTo(12143, 2));
  });

  test('a scenario may not let a start-up raise more rounds than there '
      'are', () {
    expect(
      () => loadScenario(
        softwareJson.replaceFirst('"startupRounds": 5', '"startupRounds": 6'),
      ),
      throwsA(isA<ContentException>()),
    );
  });
}
