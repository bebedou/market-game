import '../content/content_db.dart';
import '../content/software_def.dart';
import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/rng.dart';
import '../core/safe_int.dart';
import '../state/software.dart';
import '../state/software_rules.dart';
import '../state/software_tenders.dart';
import '../content/stocks_def.dart' show ListingKind;
import '../state/world_state.dart';
import 'events.dart';
import 'stocks.dart' show listingMonthRevenue, listingOf;
import 'tick_system.dart';

/// Entity keys within [RngStream.software] for tenders: a range for
/// opening them, one for rivals' bids.
const _openKeys = 4000000;
const _bidKeys = 5000000;

/// How companies buy business software (the owner's choices of 2026-11-27,
/// built 2026-11-30): each listed company by formula and each listed chain
/// spends its revenue times its sector's IT spend times the share that
/// buys software products; its fields' rivals hold all of it but what the
/// players' software wins by tender. Run by [SoftwareSystem].
abstract final class SoftwareTenders {
  /// On the first of the month: every business field's budget, its
  /// contracts' seats, prices, renewals and ends, and its new tenders.
  static void month(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareMarket market,
  ) {
    final business = def.business;
    if (business == null || world.stocks == null) return;
    final budgets = _budgets(world, context.content, def);
    for (final (i, field) in market.fields.indexed) {
      if (def.fields[i].business) field.budget = budgets[i];
    }
    _contracts(world, context, def, business, market);
    _open(world, context, def, business, market);
    // The players' software bills its contracts' seats: its customers.
    for (final software in world.software) {
      if (!software.running || !def.fields[software.field].business) {
        continue;
      }
      software.customers = 0;
      for (final contract in market.contracts) {
        if (contract.software == software.id && contract.runsOn(context.day)) {
          software.customers += contract.current;
        }
      }
    }
    // Records past what is kept go.
    final kept = context.day.number - business.keptMonths * 31;
    market
      ..tenders.removeWhere(
        (tender) => !tender.isOpen && tender.closes.number < kept,
      )
      ..contracts.removeWhere(
        (contract) => contract.ended && contract.ends.number < kept,
      );
  }

  /// Every day: the tenders closing today are weighed and awarded.
  static void day(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareMarket market,
  ) {
    final business = def.business;
    if (business == null) return;
    for (final tender in market.tenders) {
      if (!tender.isOpen || context.day < tender.closes) continue;
      _close(world, context, def, business, market, tender);
    }
  }

  /// What each field's buyers spend on software a year, by field.
  static List<Money> _budgets(
    WorldState world,
    ContentDb content,
    SoftwareDef def,
  ) {
    final budgets = List.filled(def.fields.length, Money.zero);
    for (final (:field, :budget, buyer: _) in buyers(world, content, def)) {
      budgets[field] += budget;
    }
    return budgets;
  }

  /// Every company that buys business software, with its field and what it
  /// spends on it a year.
  static List<({int field, SoftwareBuyer buyer, Money budget})> buyers(
    WorldState world,
    ContentDb content,
    SoftwareDef def,
  ) {
    final stocks = content.stocks;
    final market = world.stocks;
    final business = def.business;
    if (stocks == null || market == null || business == null) return const [];
    final fieldOf = <String, int>{
      for (final (i, field) in def.fields.indexed)
        for (final sector in field.sectors) sector: i,
    };
    final found = <({int field, SoftwareBuyer buyer, Money budget})>[];
    for (final (i, stock) in market.stocks.indexed) {
      if (!stock.running || stock.table < 0) continue;
      final listing = listingOf(stocks, market, i);
      if (listing.kind != ListingKind.formula &&
          listing.kind != ListingKind.chain) {
        continue;
      }
      final sector = stocks.sectors[listing.sector];
      final field = fieldOf[sector.key];
      if (field == null || sector.it <= Fx.zero) continue;
      final revenue = listingMonthRevenue(world, content, i);
      final budget = revenue
          .timesInt(12)
          .times(sector.it)
          .times(business.softwareShare);
      if (budget <= Money.zero) continue;
      found.add((
        field: field,
        buyer: (table: i, name: listing.name, sector: listing.sector),
        budget: budget,
      ));
    }
    return found;
  }

  /// The field's price a seat a month today.
  static Money seatPrice(WorldState world, SoftwareDef def, int field) => def
      .business!
      .seatPrice
      .times(def.fields[field].price)
      .times(world.macro.priceIndex);

  /// Each business field opens its tenders: each for one of its buyers
  /// drawn at random that has none open, a lot of its budget.
  static void _open(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareBusinessDef business,
    SoftwareMarket market,
  ) {
    final all = buyers(world, context.content, def);
    for (final (field, fieldDef) in def.fields.indexed) {
      if (!fieldDef.business) continue;
      final pool = [
        for (final entry in all)
          if (entry.field == field) entry,
      ];
      if (pool.isEmpty) continue;
      final rng = context.rng(RngStream.software, _openKeys + field);
      final reference = seatPrice(world, def, field);
      for (var n = 0; n < business.tenders; n++) {
        final (:buyer, :budget, field: _) = pool[rng.nextInt(pool.length)];
        final busy = market.tenders.any(
          (tender) =>
              tender.isOpen &&
              tender.field == field &&
              tender.buyer.table == buyer.table,
        );
        if (busy) continue;
        final lot =
            business.minLot +
            (business.maxLot - business.minLot) * rng.nextFx();
        final years =
            business.minYears +
            rng.nextInt(business.maxYears - business.minYears + 1);
        final floor =
            business.minFloor +
            (business.maxFloor - business.minFloor) * rng.nextFx();
        _tender(
          world,
          context,
          def,
          business,
          market,
          field: field,
          buyer: buyer,
          year: budget.times(lot),
          months: years * 12,
          floor: floor,
          reference: reference,
        );
      }
    }
  }

  /// Opens a tender for [year] of [buyer]'s software in [field].
  static void _tender(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareBusinessDef business,
    SoftwareMarket market, {
    required int field,
    required SoftwareBuyer buyer,
    required Money year,
    required int months,
    required Fx floor,
    required Money reference,
    bool renewal = false,
    int? seats,
  }) {
    final wanted =
        seats ??
        (reference <= Money.zero
            ? 0
            : year.cents ~/ reference.timesInt(12).cents);
    if (wanted <= 0) return;
    final value = reference.timesInt(wanted * 12);
    final open = business.openLot.times(world.macro.priceIndex);
    final tender = SoftwareTender(
      number: market.tendered++,
      field: field,
      buyer: buyer,
      seats: wanted,
      months: months,
      floor: floor,
      reference: reference,
      references: value < open ? Money.zero : value.times(business.references),
      opens: context.day,
      closes: context.day + business.openDays,
      renewal: renewal,
    );
    market.tenders.add(tender);
    context.events.add(SoftwareTenderOpened(number: tender.number));
  }

  /// Weighs [tender]'s bids, the player's if it still stands and its
  /// field's rivals', and awards it to the lowest.
  static void _close(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareBusinessDef business,
    SoftwareMarket market,
    SoftwareTender tender,
  ) {
    final standard = market.fields[tender.field].standard;
    final rng = context.rng(RngStream.software, _bidKeys + tender.number);
    Software? bidder;
    Money? best;
    if (tender.bidSoftware case final id? when tender.bidPrice != null) {
      final software = world.software[id.index];
      final company = world.companies[software.company.index];
      final lead = software.level - standard;
      if (software.status == SoftwareStatus.selling &&
          company.isActive &&
          software.field == tender.field &&
          lead >= tender.floor) {
        bidder = software;
        best = weighedBid(
          business,
          tender.bidPrice!,
          lead,
          tender.floor,
          softwareSalesEdge(world, def, id),
        );
      }
    }
    SoftwareRival? winner;
    Money? winning;
    for (final rival in market.rivals) {
      if (rival.field != tender.field || !rival.selling) continue;
      final lead = rival.level - standard;
      // The rest draws its own figure even where it can't bid, so the
      // others' draws don't depend on whether it could.
      final swing = business.bidSpread * (rng.nextFx().timesInt(2) - Fx.one);
      if (lead < tender.floor) continue;
      // A start-up needs references for a big lot, as the player does,
      // and takes on one new contract a month, having no one else to sell.
      if (rival.venture != null &&
          ((tender.references > Money.zero &&
                  _rivalReferences(world, market, rival) < tender.references) ||
              market.contracts.any(
                (contract) =>
                    contract.rival == rival.id &&
                    context.day.number - contract.starts.number < 30,
              ))) {
        continue;
      }
      final price = tender.reference
          .times(rival.price)
          .times(Fx.one - rival.discount)
          .times(Fx.one + swing);
      final weighed = weighedBid(business, price, lead, tender.floor, Fx.zero);
      if (best == null || weighed < best) {
        best = weighed;
        winner = rival;
        winning = price;
        bidder = null;
      }
    }
    final bid = tender.bidSoftware != null;
    if (bidder != null) {
      _award(world, context, market, tender, bidder);
      for (final rival in market.rivals) {
        if (rival.field != tender.field || rival.rest) continue;
        final deeper = rival.discount + business.pushBack;
        rival.discount = deeper > business.maxDiscount
            ? business.maxDiscount
            : deeper;
      }
    } else if (winner != null) {
      tender
        ..status = SoftwareTenderStatus.lost
        ..winner = winner.name
        ..winningPrice = winning;
      // A start-up bills what it wins; the others hold their share.
      if (winner.venture != null) {
        market.contracts.add(
          SoftwareContract(
            number: tender.number,
            software: const SoftwareId(-1),
            rival: winner.id,
            field: tender.field,
            buyer: tender.buyer,
            seats: tender.seats,
            revenue: listingMonthRevenue(
              world,
              context.content,
              tender.buyer.table,
            ),
            price: winning!,
            floor: tender.floor,
            months: tender.months,
            starts: context.day,
            ends: Day(context.day.number + tender.months * 365 ~/ 12),
            priceIndex: world.macro.priceIndex,
          ),
        );
      }
      if (bid && !winner.rest) {
        final eased = winner.discount - business.ease;
        winner.discount = eased.isNegative ? Fx.zero : eased;
      }
    } else {
      tender.status = SoftwareTenderStatus.lapsed;
    }
    if (bid) {
      context.events.add(
        SoftwareTenderClosed(
          number: tender.number,
          won: tender.status == SoftwareTenderStatus.won,
        ),
      );
    }
  }

  /// What start-up [rival]'s contracts running today bring in a year: its
  /// references.
  static Money _rivalReferences(
    WorldState world,
    SoftwareMarket market,
    SoftwareRival rival,
  ) {
    var references = Money.zero;
    for (final contract in market.contracts) {
      if (contract.rival == rival.id && contract.runsOn(world.today)) {
        references += contract.monthly.timesInt(12);
      }
    }
    return references;
  }

  /// [tender] goes to [software]: a contract at its bid.
  static void _award(
    WorldState world,
    TickContext context,
    SoftwareMarket market,
    SoftwareTender tender,
    Software software,
  ) {
    tender
      ..status = SoftwareTenderStatus.won
      ..winner = software.name
      ..winningPrice = tender.bidPrice;
    market.contracts.add(
      SoftwareContract(
        number: tender.number,
        software: software.id,
        field: tender.field,
        buyer: tender.buyer,
        seats: tender.seats,
        revenue: listingMonthRevenue(
          world,
          context.content,
          tender.buyer.table,
        ),
        price: tender.bidPrice!,
        floor: tender.floor,
        months: tender.months,
        starts: context.day,
        ends: Day(context.day.number + tender.months * 365 ~/ 12),
        priceIndex: world.macro.priceIndex,
      ),
    );
  }

  /// A month of the contracts: their seats follow their buyers' revenue,
  /// their prices are indexed each year, those due renew or end, and those
  /// whose software or buyer is gone end.
  static void _contracts(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareBusinessDef business,
    SoftwareMarket market,
  ) {
    final day = context.day;
    final stocks = world.stocks!;
    final index = world.macro.priceIndex;
    final renewing = <SoftwareContract>[];
    for (final contract in market.contracts) {
      if (contract.ended) continue;
      final rival = switch (contract.rival) {
        final id? => market.rivals[id.index],
        null => null,
      };
      final software = rival == null
          ? world.software[contract.software.index]
          : null;
      final buyer = contract.buyer.table < stocks.stocks.length
          ? stocks.stocks[contract.buyer.table]
          : null;
      final vendorGone = rival == null
          ? !software!.running
          : rival.status == RivalStatus.folded;
      if (vendorGone || buyer == null || !buyer.running) {
        contract.ended = true;
        if (rival == null) {
          context.events.add(
            SoftwareContractEnded(
              number: contract.number,
              software: contract.software,
              renewed: false,
            ),
          );
        }
        continue;
      }
      final revenue = listingMonthRevenue(
        world,
        context.content,
        contract.buyer.table,
      );
      if (contract.revenue > Money.zero) {
        final seats = mulDivRound(
          contract.seats,
          revenue.cents,
          contract.revenue.cents,
        );
        contract.current = seats > 0 ? seats : 1;
      }
      if (monthsSince(contract.starts, day) % 12 == 0 &&
          day > contract.starts &&
          contract.priceIndex > Fx.zero) {
        contract
          ..price = Money(
            mulDivRound(
              contract.price.cents,
              index.raw,
              contract.priceIndex.raw,
            ),
          )
          ..priceIndex = index;
      }
      if (day < contract.ends) continue;
      final level = rival?.level ?? software!.level;
      final selling =
          rival?.selling ?? software!.status == SoftwareStatus.selling;
      final lead = level - market.fields[contract.field].standard;
      final reference = seatPrice(world, def, contract.field);
      final renewed =
          selling &&
          lead >= contract.floor &&
          contract.price <= reference.times(business.renewPrice);
      if (renewed) {
        contract
          ..ends = Day(contract.ends.number + contract.months * 365 ~/ 12)
          ..renewals += 1;
      } else {
        contract.ended = true;
        renewing.add(contract);
      }
      if (rival == null) {
        context.events.add(
          SoftwareContractEnded(
            number: contract.number,
            software: contract.software,
            renewed: renewed,
          ),
        );
      }
    }
    // Contracts that didn't renew go out to tender again.
    for (final contract in renewing) {
      _tender(
        world,
        context,
        def,
        business,
        market,
        field: contract.field,
        buyer: contract.buyer,
        year: contract.monthly.timesInt(12),
        months: contract.months,
        floor: contract.floor,
        reference: seatPrice(world, def, contract.field),
        renewal: true,
        seats: contract.current,
      );
    }
  }

  /// What a business field's rivals named [name] bill a year: their share,
  /// among the field's rivals by the scenario's shares, of what its buyers
  /// spend beyond the players' contracts.
  static Money rivalYear(
    WorldState world,
    SoftwareDef def,
    SoftwareRival rival,
  ) => businessRivalYear(world, def, rival);
}

/// Whole calendar months from [from] to [to].
int monthsSince(Day from, Day to) =>
    (to.date.year - from.date.year) * 12 + to.date.month - from.date.month;
