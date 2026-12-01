import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../persistence/state_io.dart';

/// Append only.
enum LicenceStatus {
  /// Asked for, until it expires or is answered.
  offered,
  running,

  /// Ran its term, or its licensee or its software went.
  ended,
  declined,

  /// Not answered in time.
  lapsed,

  /// The retired IP was sold outright instead.
  sold,
}

/// A licence of an IP between a player's software and a rival. Licensed
/// out ([outward]), a rival behind [software] asks for its IP of
/// [generation] and pays [royalty] of its revenue for its term, or, for a
/// retired IP, [price] to buy it outright; licensed in, [software] builds
/// on rival [rival]'s generation [generation] and pays [royalty] of its own
/// revenue.
final class SoftwareLicence {
  SoftwareLicence({
    required this.number,
    required this.outward,
    required this.software,
    required this.generation,
    required this.rival,
    required this.royalty,
    required this.price,
    required this.level,
    required this.offered,
    required this.expires,
    this.status = LicenceStatus.offered,
    this.starts,
    this.ends,
    this.paid = Money.zero,
  });

  SoftwareLicence.read(StateReader reader)
    : number = reader.readInt(),
      outward = reader.readBool(),
      software = SoftwareId(reader.readInt()),
      generation = reader.readInt(),
      rival = SoftwareRivalId(reader.readInt()),
      royalty = Fx.raw(reader.readInt()),
      price = Money(reader.readInt()),
      level = Fx.raw(reader.readInt()),
      offered = Day(reader.readInt()),
      expires = Day(reader.readInt()),
      status = LicenceStatus.values[reader.readInt()],
      starts = switch (reader.readNullableInt()) {
        final day? => Day(day),
        null => null,
      },
      ends = switch (reader.readNullableInt()) {
        final day? => Day(day),
        null => null,
      },
      paid = Money(reader.readInt());

  final int number;
  final bool outward;
  final SoftwareId software;
  final int generation;
  final SoftwareRivalId rival;

  /// The share of the licensee's revenue it pays a month.
  final Fx royalty;

  /// What the rival offers to buy a retired IP outright; nothing for an IP
  /// in use.
  final Money price;

  /// The level the licensee's product comes to.
  final Fx level;
  final Day offered;
  final Day expires;
  LicenceStatus status;
  Day? starts;
  Day? ends;

  /// What it has paid in royalties, or for the IP.
  Money paid;

  bool get running => status == LicenceStatus.running;

  void write(StateWriter writer) {
    writer
      ..writeInt(number)
      ..writeBool(outward)
      ..writeInt(software.index)
      ..writeInt(generation)
      ..writeInt(rival.index)
      ..writeInt(royalty.raw)
      ..writeInt(price.cents)
      ..writeInt(level.raw)
      ..writeInt(offered.number)
      ..writeInt(expires.number)
      ..writeInt(status.index)
      ..writeNullableInt(starts?.number)
      ..writeNullableInt(ends?.number)
      ..writeInt(paid.cents);
  }
}
