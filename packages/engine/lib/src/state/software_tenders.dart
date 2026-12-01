import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../persistence/state_io.dart';
import 'startups.dart' show startupsVersion;

/// The save version from which companies buy business software: fields
/// sold to businesses, their tenders and contracts, rivals' discounts and
/// sales people.
const softwareTendersVersion = 49;

/// Append only.
enum SoftwareTenderStatus {
  open,

  /// Awarded to the player's software that bid.
  won,

  /// Awarded to a rival.
  lost,

  /// No vendor met its floor.
  lapsed,
}

/// A company buying business software, by its place in the stock market's
/// table and its name, as a tender or contract records it.
typedef SoftwareBuyer = ({int table, String name, int sector});

/// A company seeking a vendor for part of its software: so many seats a
/// month for so many months, of software at least [floor] over its field's
/// standard. Open until [closes]; the player's software may bid, and the
/// field's rivals do.
final class SoftwareTender {
  SoftwareTender({
    required this.number,
    required this.field,
    required this.buyer,
    required this.seats,
    required this.months,
    required this.floor,
    required this.reference,
    required this.references,
    required this.opens,
    required this.closes,
    this.renewal = false,
    this.status = SoftwareTenderStatus.open,
    this.bidSoftware,
    this.bidPrice,
    this.winner,
    this.winningPrice,
  });

  SoftwareTender.read(StateReader reader)
    : number = reader.readInt(),
      field = reader.readInt(),
      buyer = (
        table: reader.readInt(),
        name: reader.readString(),
        sector: reader.readInt(),
      ),
      seats = reader.readInt(),
      months = reader.readInt(),
      floor = Fx.raw(reader.readInt()),
      reference = Money(reader.readInt()),
      references = Money(reader.readInt()),
      opens = Day(reader.readInt()),
      closes = Day(reader.readInt()),
      renewal = reader.readBool(),
      status = SoftwareTenderStatus.values[reader.readInt()],
      bidSoftware = switch (reader.readNullableInt()) {
        final index? => SoftwareId(index),
        null => null,
      },
      bidPrice = switch (reader.readNullableInt()) {
        final cents? => Money(cents),
        null => null,
      },
      winner = reader.readBool() ? reader.readString() : null,
      winningPrice = switch (reader.readNullableInt()) {
        final cents? => Money(cents),
        null => null,
      };

  final int number;

  /// Its place in `SoftwareDef.fields`.
  final int field;
  final SoftwareBuyer buyer;

  /// The seats it wants, and for how many months.
  final int seats;
  final int months;

  /// The least lead over the field's standard it asks.
  final Fx floor;

  /// The field's price a seat a month when it opened: what bids are
  /// weighed against.
  final Money reference;

  /// What a vendor's contracts must come to a year to bid; nothing for a
  /// small lot.
  final Money references;
  final Day opens;
  final Day closes;

  /// Whether it puts out again a contract that ended without renewing.
  final bool renewal;
  SoftwareTenderStatus status;

  /// The player's bid, if any: the software and its price a seat a month.
  SoftwareId? bidSoftware;
  Money? bidPrice;

  /// Who won it and at what price a seat, once closed: the player's
  /// software's name, or a rival's.
  String? winner;
  Money? winningPrice;

  bool get isOpen => status == SoftwareTenderStatus.open;

  /// What it is worth a year at [price] a seat a month.
  Money yearAt(Money price) => price.timesInt(seats * 12);

  void write(StateWriter writer) {
    writer
      ..writeInt(number)
      ..writeInt(field)
      ..writeInt(buyer.table)
      ..writeString(buyer.name)
      ..writeInt(buyer.sector)
      ..writeInt(seats)
      ..writeInt(months)
      ..writeInt(floor.raw)
      ..writeInt(reference.cents)
      ..writeInt(references.cents)
      ..writeInt(opens.number)
      ..writeInt(closes.number)
      ..writeBool(renewal)
      ..writeInt(status.index)
      ..writeNullableInt(bidSoftware?.index)
      ..writeNullableInt(bidPrice?.cents)
      ..writeBool(winner != null);
    if (winner case final winner?) writer.writeString(winner);
    writer.writeNullableInt(winningPrice?.cents);
  }
}

/// A company's contract with the player's software: [seats] at [price] a
/// seat a month from [starts] until [ends], its seats growing and
/// shrinking with the buyer's revenue against [revenue], what it sold a
/// month when it signed; its price indexed each year.
final class SoftwareContract {
  SoftwareContract({
    required this.number,
    required this.software,
    required this.field,
    required this.buyer,
    required this.seats,
    required this.revenue,
    required this.price,
    required this.floor,
    required this.months,
    required this.starts,
    required this.ends,
    required this.priceIndex,
    this.ended = false,
    this.renewals = 0,
    this.rival,
  }) : current = seats;

  SoftwareContract.read(StateReader reader)
    : number = reader.readInt(),
      software = SoftwareId(reader.readInt()),
      field = reader.readInt(),
      buyer = (
        table: reader.readInt(),
        name: reader.readString(),
        sector: reader.readInt(),
      ),
      seats = reader.readInt(),
      current = reader.readInt(),
      revenue = Money(reader.readInt()),
      price = Money(reader.readInt()),
      floor = Fx.raw(reader.readInt()),
      months = reader.readInt(),
      starts = Day(reader.readInt()),
      ends = Day(reader.readInt()),
      priceIndex = Fx.raw(reader.readInt()),
      ended = reader.readBool(),
      renewals = reader.readInt(),
      rival = reader.version >= startupsVersion
          ? switch (reader.readNullableInt()) {
              final index? => SoftwareRivalId(index),
              null => null,
            }
          : null;

  /// The number of the tender it came from.
  final int number;

  /// The player's software it is with, unless a start-up's, [rival]; a
  /// start-up's become its software's when the player buys it.
  SoftwareId software;
  SoftwareRivalId? rival;
  final int field;
  final SoftwareBuyer buyer;

  /// The seats signed for, and those it bills now.
  final int seats;
  int current;

  /// What the buyer sold a month when it signed.
  final Money revenue;

  /// What a seat costs a month, indexed to prices each year.
  Money price;

  /// The least lead over the standard it asks of the software, to renew.
  final Fx floor;

  /// Its term, renewed for as long again.
  final int months;
  final Day starts;
  Day ends;

  /// The price index when [price] was last set.
  Fx priceIndex;

  /// Whether it ended: not renewed, its software gone or its buyer.
  bool ended;
  int renewals;

  /// What it bills a month now.
  Money get monthly => price.timesInt(current);

  /// Whether it runs on [day].
  bool runsOn(Day day) => !ended && starts <= day && day < ends;

  void write(StateWriter writer) {
    writer
      ..writeInt(number)
      ..writeInt(software.index)
      ..writeInt(field)
      ..writeInt(buyer.table)
      ..writeString(buyer.name)
      ..writeInt(buyer.sector)
      ..writeInt(seats)
      ..writeInt(current)
      ..writeInt(revenue.cents)
      ..writeInt(price.cents)
      ..writeInt(floor.raw)
      ..writeInt(months)
      ..writeInt(starts.number)
      ..writeInt(ends.number)
      ..writeInt(priceIndex.raw)
      ..writeBool(ended)
      ..writeInt(renewals)
      ..writeNullableInt(rival?.index);
  }
}
