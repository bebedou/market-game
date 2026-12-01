import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../persistence/state_io.dart';
import 'software.dart';

/// The save version from which start-ups have named teams, cash and rounds
/// the player may invest in, the player may buy one outright, and software
/// companies license their IP.
const startupsVersion = 50;

/// How a start-up ended. Append only.
enum VentureEnd {
  /// Out of cash with no one to fund it: its people went back on the
  /// market.
  folded,

  /// Bought by its field's leading named rival.
  sold,

  /// Bought outright by the player.
  bought,
}

/// A stake in a start-up held by the player: by their holding or one of
/// their companies, its [owner] (see `holdingOwner`), [share] of it, bought
/// for [cost]. Once sold, written off or bought out, [proceeds] says what
/// it came to.
final class VentureStake {
  VentureStake({
    required this.owner,
    required this.share,
    required this.cost,
    this.proceeds,
  });

  VentureStake.read(StateReader reader)
    : owner = reader.readInt(),
      share = Fx.raw(reader.readInt()),
      cost = Money(reader.readInt()),
      proceeds = switch (reader.readNullableInt()) {
        final cents? => Money(cents),
        null => null,
      };

  /// Who holds it; a merged company's go to the one it merged into.
  int owner;
  Fx share;
  Money cost;
  Money? proceeds;

  /// Whether it is still held.
  bool get held => proceeds == null;

  void write(StateWriter writer) {
    writer
      ..writeInt(owner)
      ..writeInt(share.raw)
      ..writeInt(cost.cents)
      ..writeNullableInt(proceeds?.cents);
  }
}

/// A start-up's round, open until [closes]: [money] for [share] of it
/// after the round, which values it at [value] before. The player's
/// holders put in [pledged] as they invest; at the close other investors
/// take what is left.
final class VentureRound {
  VentureRound({
    required this.series,
    required this.share,
    required this.value,
    required this.money,
    required this.opens,
    required this.closes,
  }) : pledged = [];

  VentureRound.read(StateReader reader)
    : series = reader.readInt(),
      share = Fx.raw(reader.readInt()),
      value = Money(reader.readInt()),
      money = Money(reader.readInt()),
      opens = Day(reader.readInt()),
      closes = Day(reader.readInt()),
      pledged = [
        for (var i = 0, n = reader.readInt(); i < n; i++)
          (owner: reader.readInt(), money: Money(reader.readInt())),
      ];

  /// 0 the seed round, 1 Series A and so on.
  final int series;
  final Fx share;
  final Money value;
  final Money money;
  final Day opens;
  final Day closes;
  final List<({int owner, Money money})> pledged;

  /// What the player's holders have put in so far.
  Money get taken => pledged.fold(Money.zero, (sum, p) => sum + p.money);

  /// What is left for others to take.
  Money get left => money - taken;

  void write(StateWriter writer) {
    writer
      ..writeInt(series)
      ..writeInt(share.raw)
      ..writeInt(value.cents)
      ..writeInt(money.cents)
      ..writeInt(opens.number)
      ..writeInt(closes.number)
      ..writeInt(pledged.length);
    for (final (:owner, :money) in pledged) {
      writer
        ..writeInt(owner)
        ..writeInt(money.cents);
    }
  }
}

/// What a start-up has that a rival run by formula doesn't: a country it
/// works from, its cash, its owners and rounds, its stage and its months,
/// and its IP at cost. Its people are key people working for it (see
/// `KeyPerson.rival`); what they build sets its pace.
final class Venture {
  Venture({required this.country, required this.cash, required Day founded})
    : investors = Fx.zero,
      rounds = [],
      stakes = [],
      history = [],
      stage = SoftwareStage.startUp,
      stageSince = founded,
      ipBook = Money.zero,
      marketing = Money.zero;

  Venture.read(StateReader reader)
    : country = CountryId(reader.readInt()),
      cash = Money(reader.readInt()),
      investors = Fx.raw(reader.readInt()),
      rounds = [
        for (var i = 0, n = reader.readInt(); i < n; i++)
          FundingRound.read(reader, position: i),
      ],
      round = reader.readBool() ? VentureRound.read(reader) : null,
      stakes = [
        for (var i = 0, n = reader.readInt(); i < n; i++)
          VentureStake.read(reader),
      ],
      stage = SoftwareStage.values[reader.readInt()],
      stageSince = Day(reader.readInt()),
      history = [
        for (var i = 0, n = reader.readInt(); i < n; i++)
          SoftwareMonth.read(reader),
      ],
      ipBook = Money(reader.readInt()),
      marketing = Money(reader.readInt()),
      end = switch (reader.readNullableInt()) {
        final index? => VentureEnd.values[index],
        null => null,
      },
      ended = switch (reader.readNullableInt()) {
        final day? => Day(day),
        null => null,
      },
      buyer = switch (reader.readNullableInt()) {
        final index? => SoftwareRivalId(index),
        null => null,
      },
      price = switch (reader.readNullableInt()) {
        final cents? => Money(cents),
        null => null,
      };

  /// Where it works from: its people are paid at that country's wages.
  final CountryId country;

  /// Its cash: what its founders and rounds put in, less what it has
  /// spent, plus what it has billed.
  Money cash;

  /// The share of it outside its founders: other investors and the
  /// player's stakes.
  Fx investors;
  final List<FundingRound> rounds;

  /// The round it has open, if any.
  VentureRound? round;

  /// The player's stakes, held and past.
  final List<VentureStake> stakes;
  SoftwareStage stage;
  Day stageSince;

  /// Its months, oldest first, at most `softwareHistoryMonths`.
  final List<SoftwareMonth> history;

  /// What its team cost while building its IP, less amortisation.
  Money ipBook;

  /// What it spends on marketing a month.
  Money marketing;

  /// How and when it ended, and, sold or bought, to whom (null for the
  /// player) and for how much.
  VentureEnd? end;
  Day? ended;
  SoftwareRivalId? buyer;
  Money? price;

  /// The share the player's holders own.
  Fx get playerShare => stakes.fold(
    Fx.zero,
    (sum, stake) => stake.held ? sum + stake.share : sum,
  );

  /// The player's stake held by [owner], if any.
  VentureStake? stakeOf(int owner) {
    for (final stake in stakes) {
      if (stake.held && stake.owner == owner) return stake;
    }
    return null;
  }

  void record(SoftwareMonth month) {
    history.add(month);
    if (history.length > softwareHistoryMonths) history.removeAt(0);
  }

  void write(StateWriter writer) {
    writer
      ..writeInt(country.index)
      ..writeInt(cash.cents)
      ..writeInt(investors.raw)
      ..writeInt(rounds.length);
    for (final round in rounds) {
      round.write(writer);
    }
    writer.writeBool(round != null);
    round?.write(writer);
    writer.writeInt(stakes.length);
    for (final stake in stakes) {
      stake.write(writer);
    }
    writer
      ..writeInt(stage.index)
      ..writeInt(stageSince.number)
      ..writeInt(history.length);
    for (final month in history) {
      month.write(writer);
    }
    writer
      ..writeInt(ipBook.cents)
      ..writeInt(marketing.cents)
      ..writeNullableInt(end?.index)
      ..writeNullableInt(ended?.number)
      ..writeNullableInt(buyer?.index)
      ..writeNullableInt(price?.cents);
  }
}
