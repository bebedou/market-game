@TestOn('vm')
library;

import 'dart:io';

import 'package:engine/engine.dart';
import 'package:engine/src/state/invariants.dart';
import 'package:engine/src/state/software.dart';
import 'package:engine/src/state/software_rules.dart';
import 'package:engine/src/state/software_tenders.dart';
import 'package:engine/src/state/talent.dart';
import 'package:test/test.dart';

/// The prototype with the countries and the stock market, whose listed
/// companies buy business software, its player rich enough to fund a
/// software company for a while.
final _content = loadScenario(
  File('../../content/scenarios/prototype.json').readAsStringSync(),
  national: loadCountryTable(
    File('../../content/countries/euro.json').readAsStringSync(),
    File('../../content/countries/calibration.json').readAsStringSync(),
  ),
  stocks: File('../../content/stocks/companies.json').readAsStringSync(),
);

final _def = _content.software!;

int _field(String key) => _def.fields.indexWhere((field) => field.id == key);

void main() {
  /// A holding start that founds business software in [field], its first
  /// version on sale [lead] over the standard, with a salesperson unless
  /// [sales] is false; on the first of a month, the tenders open.
  (Simulation, Software) founded({
    String field = 'banking',
    String lead = '0.20',
    bool sales = true,
  }) {
    final game = Simulation.newGame(
      _content,
      seed: 1,
      start: const GameStart.holding('Holding'),
      citiesAsleep: true,
    );
    final player = game.world.player;
    game.submit(
      StartSoftware(
        player,
        name: 'Tessel',
        country: _content.countries.first.id,
        capital: game.observe(player).cash,
        field: _field(field),
      ),
    );
    game.step();
    final software = game.world.software.single;
    final market = game.world.softwareMarket!;
    software
      ..status = SoftwareStatus.selling
      ..launchedOn = game.today;
    software.current
      ..status = IpStatus.inUse
      ..launchedOn = game.today
      ..level = market.fields[software.field].standard + Fx.parse(lead);
    if (sales) {
      final person = game.world.keyPeople.firstWhere(
        (p) =>
            p.forSoftware &&
            p.status == KeyStatus.candidate &&
            p.role == KeyRole.sales,
      );
      game.submit(
        HireSoftwarePerson(player, software: software.id, person: person.id),
      );
    }
    do {
      game.step();
    } while (!game.today.isFirstOfMonth);
    game.step();
    return (game, software);
  }

  test('the prototype sells business software in four fields, each with '
      'a named vendor and other vendors, and no consumers', () {
    final business = [
      for (final field in _def.fields)
        if (field.business) field.id,
    ];
    expect(business, ['operations', 'commerce', 'banking', 'communications']);
    final market = initialSoftwareMarket(_def, _content.startDay);
    for (final (i, field) in _def.fields.indexed) {
      if (!field.business) continue;
      final rivals = market.rivals.where((r) => r.field == i).toList();
      expect(rivals, hasLength(2));
      expect(rivals.where((r) => r.rest), hasLength(1));
      expect(rivals.every((r) => r.customers == 0), isTrue);
      expect(market.fields[i].customers, 0);
    }
  });

  test('on the first of the month each business field has its buyers\' '
      'budget and opens its tenders', () {
    final (game, software) = founded();
    final market = game.world.softwareMarket!;
    for (final (i, field) in _def.fields.indexed) {
      if (!field.business) continue;
      expect(market.fields[i].budget > Money.zero, isTrue, reason: field.id);
    }
    final banking = _field('banking');
    final open = market.tenders
        .where((t) => t.isOpen && t.field == banking)
        .toList();
    expect(open, isNotEmpty);
    expect(open.length <= _def.business!.tenders, isTrue);
    final price = _def.business!.seatPrice
        .times(_def.fields[banking].price)
        .times(game.world.macro.priceIndex);
    for (final tender in open) {
      expect(tender.reference, price);
      expect(tender.seats > 0, isTrue);
      expect(tender.closes, tender.opens + _def.business!.openDays);
    }
  });

  test('a bid well ahead of the rivals wins the tender: a contract billed '
      'from then on, its seats the product\'s customers', () {
    final (game, software) = founded();
    final market = game.world.softwareMarket!;
    final tender = market.tenders.firstWhere(
      (t) =>
          t.isOpen && t.field == software.field && t.references == Money.zero,
    );
    final price = tender.reference.times(Fx.parse('0.90'));
    game.submit(
      BidSoftwareTender(
        game.world.player,
        software: software.id,
        tender: tender.number,
        price: price,
      ),
    );
    game.step();
    expect(tender.bidSoftware, software.id);
    while (tender.isOpen) {
      game.step();
    }
    expect(tender.status, SoftwareTenderStatus.won);
    final contract = market.contracts.single;
    expect(contract.price, price);
    expect(contract.seats, tender.seats);
    expect(softwareRevenue(game.world, _def, software), contract.monthly);
    do {
      game.step();
    } while (!game.today.isFirstOfMonth);
    game.step();
    expect(software.customers, contract.current);
    expect(softwareServing(_def, software), _def.business!.serving);
    expect(invariantViolations(game.world), isEmpty);
  });

  test('a bid needs a salesperson, the floor and, for a big lot, '
      'references; business software has no list price', () {
    final (game, software) = founded(sales: false);
    final player = game.world.player;
    final market = game.world.softwareMarket!;
    final tender = market.tenders.firstWhere(
      (t) => t.isOpen && t.field == software.field,
    );
    String refusal(Command command) {
      game.submit(command);
      return game.step().rejections.single.reason.key;
    }

    final bid = BidSoftwareTender(
      player,
      software: software.id,
      tender: tender.number,
      price: tender.reference,
    );
    expect(
      refusal(bid),
      tender.references > Money.zero ? 'tenderReferences' : 'noSalesCapacity',
    );
    software.current.level =
        market.fields[software.field].standard +
        tender.floor -
        Fx.parse('0.01');
    expect(refusal(bid), 'belowTenderFloor');
    expect(
      refusal(
        SetSoftwarePrice(
          player,
          software: software.id,
          price: Money.parse('10.00'),
        ),
      ),
      'businessByTender',
    );
  });

  test('a contract renews at its end while the software meets its floor, '
      'and otherwise goes out to tender again', () {
    final (game, software) = founded();
    final market = game.world.softwareMarket!;
    final buyer = market.tenders.first.buyer;
    SoftwareContract sign(int number) {
      final contract = SoftwareContract(
        number: number,
        software: software.id,
        field: software.field,
        buyer: buyer,
        seats: 100,
        revenue: Money.zero,
        price: Money.parse('50.00'),
        floor: Fx.zero,
        months: 12,
        starts: Day(game.today.number - 365),
        ends: game.today + 1,
        priceIndex: game.world.macro.priceIndex,
      );
      market.contracts.add(contract);
      return contract;
    }

    final kept = sign(-1);
    do {
      game.step();
    } while (!game.today.isFirstOfMonth);
    game.step();
    expect(kept.ended, isFalse);
    expect(kept.renewals, 1);
    // Fallen under its floor, the next one ends and is put out again.
    software.current.level =
        market.fields[software.field].standard - Fx.parse('0.05');
    final lost = sign(-2)..ends = game.today + 1;
    final before = market.tendered;
    do {
      game.step();
    } while (!game.today.isFirstOfMonth);
    game.step();
    expect(lost.ended, isTrue);
    final again = market.tenders.where(
      (t) => t.number >= before && t.renewal && t.buyer.table == buyer.table,
    );
    expect(again, hasLength(1));
    expect(again.single.seats, lost.current);
  });
}
