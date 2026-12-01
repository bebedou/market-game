// What backing start-ups returns: a holding start left alone for some
// years, every round a start-up opens noted with what an investor could
// see then (what its team built a month against what a team reputed as
// they are builds) and what they couldn't (whether it has a star, a
// level-4 builder). At the end each round is followed to its outcome:
// sold (its share of the price, after later rounds' dilution), folded
// (nothing), or still running (its share of the latest round's value, on
// paper). Prints, per way of picking, the bets, how they ended, their
// multiples and what a portfolio putting the same into each returns a
// year.
//
//   dart run tool/startup_balance.dart [--seeds 1-2] [--years 12] [--light]
//
// With --light, the prototype runs without the countries and the stock
// market: faster, but business software has no buyers.
import 'dart:io';
import 'dart:math' as math;

import 'package:engine/engine.dart';
import 'package:engine/src/observation/startup_view.dart' show builtPerMonth;
import 'package:engine/src/state/software.dart' show fieldRise;
import 'package:engine/src/state/software_rules.dart';
import 'package:engine/src/state/startup_rules.dart';

typedef _Bet = ({
  int seed,
  SoftwareRivalId rival,
  int series,
  Day day,
  Fx share,
  Money value,
  Fx built,
  Fx reputed,
  Fx rise,
  bool star,
  String field,
});

void main(List<String> args) {
  String option(String name, String fallback) =>
      args.contains(name) ? args[args.indexOf(name) + 1] : fallback;
  final seeds = option('--seeds', '1-2').split('-').map(int.parse).toList();
  final years = int.parse(option('--years', '12'));
  final root = Platform.script.resolve('../../../content/');
  String read(String path) =>
      File(root.resolve(path).toFilePath()).readAsStringSync();
  var json = read('scenarios/prototype.json');
  // --set "key" value, for the start-ups' settings: replaces "key": "...".
  for (var i = 0; i < args.length - 2; i++) {
    if (args[i] != '--set') continue;
    final key = args[i + 1];
    final value = args[i + 2];
    // Whole numbers go in bare, amounts and ratios as strings.
    final written = RegExp(r'^\d+$').hasMatch(value) ? value : '"$value"';
    final found = RegExp('"$key": ("[^"]*"|\\d+)');
    if (found.hasMatch(json)) {
      json = json.replaceFirst(found, '"$key": $written');
    } else {
      json = json.replaceFirst(
        '"earlyPremium":',
        '"$key": $written, "earlyPremium":',
      );
    }
    stdout.writeln('$key = $value');
  }
  final content = args.contains('--light')
      ? loadScenario(json)
      : loadScenario(
          json,
          national: loadCountryTable(
            read('countries/euro.json'),
            read('countries/calibration.json'),
          ),
          stocks: read('stocks/companies.json'),
        );
  final def = content.software!;
  final bets = <_Bet>[];
  final outcomes = <(int, SoftwareRivalId), _Outcome>{};
  for (var seed = seeds.first; seed <= seeds.last; seed++) {
    final game = Simulation.newGame(
      content,
      seed: seed,
      start: const GameStart.holding('Holding'),
      citiesAsleep: true,
    );
    final end = Day(game.today.number + years * 365);
    var founded = 0;
    while (game.today < end) {
      final result = game.step();
      for (final event in result.events) {
        if (event is! StartupRoundOpened) continue;
        final rival = game.world.softwareMarket!.rivals[event.rival.index];
        final people = venturePeople(game.world, rival.id);
        final field = game.world.softwareMarket!.fields[rival.field];
        bets.add((
          seed: seed,
          rival: rival.id,
          series: event.series,
          day: result.day,
          share: rival.venture!.round!.share,
          value: rival.venture!.round!.value + rival.venture!.round!.money,
          built: builtPerMonth(def, rival),
          rise: fieldRise(def, rival.field),
          reputed: softwareProgress(
            def,
            peopleBuildPower(def, people, shown: true),
            rival.level - field.standard,
          ),
          star: people.any((p) => p.level >= 4 && p.role != KeyRole.sales),
          field: def.fields[rival.field].id,
        ));
      }
      if (game.today.isFirstOfMonth && game.today.date.month == 1) {
        final market = game.world.softwareMarket!;
        final live = market.rivals.where(
          (r) => r.venture != null && r.venture!.end == null,
        );
        founded = market.rivals.where((r) => r.venture != null).length;
        stdout.writeln(
          'seed $seed ${game.today.date.year}: $founded founded, '
          '${live.length} running, '
          '${live.where((r) => r.selling).length} selling',
        );
      }
    }
    final market = game.world.softwareMarket!;
    for (final rival in market.rivals) {
      final venture = rival.venture;
      if (venture == null) continue;
      outcomes[(seed, rival.id)] = (
        rounds: List.of(venture.rounds),
        end: venture.end,
        ended: venture.ended ?? game.today,
        price: venture.price ?? Money.zero,
        onPaper: venture.end == null ? lastRoundValue(venture) : Money.zero,
        name: rival.name,
        stage: venture.stage,
      );
    }
    final ended = market.rivals.where((r) => r.venture?.end != null);
    stdout.writeln(
      'seed $seed: ${market.rivals.where((r) => r.venture != null).length} '
      'start-ups, ${ended.where((r) => r.venture!.end == VentureEnd.folded).length} '
      'folded, ${ended.where((r) => r.venture!.end == VentureEnd.sold).length} sold',
    );
    for (final rival in market.rivals) {
      final venture = rival.venture;
      if (venture == null || venture.end != VentureEnd.sold) continue;
      stdout.writeln(
        '  sold ${rival.name} (${def.fields[rival.field].id}) to '
        '${market.rivals[venture.buyer!.index].name} for '
        '${_short(venture.price!)} after '
        '${(venture.ended!.number - rival.founded.number) ~/ 30} months',
      );
    }
  }
  void report(String title, bool Function(_Bet bet) picked) {
    final chosen = [
      for (final bet in bets)
        if (picked(bet)) bet,
    ];
    if (chosen.isEmpty) {
      stdout.writeln('$title: none');
      return;
    }
    final results = [
      for (final bet in chosen) _result(bet, outcomes[(bet.seed, bet.rival)]!),
    ];
    final multiples = [for (final r in results) r.multiple]..sort();
    final folded = results.where((r) => r.how == 'folded').length;
    final sold = results.where((r) => r.how == 'sold').length;
    final mean = multiples.reduce((a, b) => a + b) / multiples.length;
    stdout.writeln(
      '$title: ${chosen.length} bets, $folded folded, $sold sold, '
      '${results.length - folded - sold} running; multiple median '
      '${multiples[multiples.length ~/ 2].toStringAsFixed(2)}, mean '
      '${mean.toStringAsFixed(2)}, best ${multiples.last.toStringAsFixed(1)}; '
      'a year ${(_irr(results) * 100).toStringAsFixed(1)}%',
    );
  }

  final valued = [
    for (final bet in bets)
      if (bet.series == 0)
        for (final round in outcomes[(bet.seed, bet.rival)]!.rounds)
          if (round.series == 0) round.value + round.money,
  ]..sort((a, b) => a.cents.compareTo(b.cents));
  if (valued.isNotEmpty) {
    stdout.writeln(
      'Seed post-money: median ${_short(valued[valued.length ~/ 2])}, '
      'tenth ${_short(valued[valued.length ~/ 10])}, '
      'ninetieth ${_short(valued[valued.length * 9 ~/ 10])}',
    );
  }
  stdout.writeln('');
  report('Every seed round', (bet) => bet.series == 0);
  report('Every round', (bet) => true);
  report(
    'Seeds building faster than reputed (1.2x)',
    (bet) =>
        bet.series == 0 &&
        bet.reputed > Fx.zero &&
        bet.built.raw >= bet.reputed.raw * 12 ~/ 10,
  );
  report(
    'Seeds building slower than reputed',
    (bet) => bet.series == 0 && bet.built < bet.reputed,
  );
  report('Seeds with a star', (bet) => bet.series == 0 && bet.star);
  report(
    'Seeds building twice the standard',
    (bet) => bet.series == 0 && bet.built.raw >= bet.rise.raw * 2,
  );
  report(
    'Seeds building under 1.5x the standard',
    (bet) => bet.series == 0 && bet.built.raw < bet.rise.raw * 3 ~/ 2,
  );
  report(
    'Seeds valued under 1m',
    (bet) => bet.series == 0 && bet.value < Money.parse('1000000.00'),
  );
  report(
    'Seeds valued over 5m',
    (bet) => bet.series == 0 && bet.value > Money.parse('5000000.00'),
  );
  report('Seeds without a star', (bet) => bet.series == 0 && !bet.star);
  report('Series A', (bet) => bet.series == 1);
  report('Series B and later', (bet) => bet.series >= 2);
}

typedef _Outcome = ({
  List<FundingRound> rounds,
  VentureEnd? end,
  Day ended,
  Money price,
  Money onPaper,
  String name,
  SoftwareStage stage,
});

typedef _Result = ({double multiple, double years, String how});

/// What a bet of the whole of [bet]'s round came to: its share after the
/// rounds that followed, of the price, nothing, or the value on paper.
_Result _result(_Bet bet, _Outcome outcome) {
  final rounds = outcome.rounds;
  final at = rounds.indexWhere((r) => r.series == bet.series);
  if (at < 0) {
    // Its round hadn't closed by the end.
    return (multiple: 1.0, years: 0.1, how: 'running');
  }
  final round = rounds[at];
  var share = round.share.raw / Fx.scale;
  for (final later in rounds.skip(at + 1)) {
    share *= 1 - later.share.raw / Fx.scale;
  }
  final money = round.money.cents.toDouble();
  final years = math.max(0.1, (outcome.ended.number - round.day.number) / 365);
  return switch (outcome.end) {
    VentureEnd.folded => (multiple: 0.0, years: years, how: 'folded'),
    VentureEnd.sold => (
      multiple: outcome.price.cents * share / money,
      years: years,
      how: 'sold',
    ),
    _ => (
      multiple: outcome.onPaper.cents * share / money,
      years: years,
      how: 'running',
    ),
  };
}

/// The yearly return of putting one into each of [results] at once and
/// getting their multiple back after their years.
double _irr(List<_Result> results) {
  double value(double rate) {
    var total = 0.0;
    for (final r in results) {
      total += r.multiple / math.pow(1 + rate, r.years) - 1;
    }
    return total;
  }

  var low = -0.99;
  var high = 10.0;
  if (value(high) > 0) return high;
  if (value(low) < 0) return low;
  for (var i = 0; i < 100; i++) {
    final mid = (low + high) / 2;
    if (value(mid) > 0) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return (low + high) / 2;
}

String _short(Money money) {
  final euros = money.cents / 100;
  if (euros >= 1e9) return '${(euros / 1e9).toStringAsFixed(2)}bn';
  if (euros >= 1e6) return '${(euros / 1e6).toStringAsFixed(1)}m';
  return '${(euros / 1e3).toStringAsFixed(0)}k';
}
