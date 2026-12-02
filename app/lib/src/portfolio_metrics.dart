import 'dart:math' as math;

import 'package:engine/engine.dart';

/// A calendar year of the player's own portfolio: its time-weighted
/// return, its benchmark index's with dividends reinvested, the dividends
/// it received, and its result in money (what it gained in value beyond
/// what went in, plus its dividends). [year] is the current one until it
/// ends.
typedef PortfolioYear = ({
  int year,
  double twr,
  double? index,
  Money dividends,
  Money result,
});

/// What an investor reads off the player's own portfolio, from the
/// engine's record (see [PortfolioView]). Returns are fractions (0.12 for
/// 12%), before tax, dividends included. Over less than a year,
/// [annualised] is false and the returns are the period's own; from a
/// year on, [twrAnnual], [irr] and [indexAnnual] are a year's.
typedef PortfolioMetrics = ({
  Day since,
  bool annualised,
  Money netInvested,
  double twr,
  double twrAnnual,
  double? irr,
  double? index,
  double? indexAnnual,
  Money dividendsTotal,
  Money dividendsYear,
  Money dividendsTwelveMonths,
  List<PortfolioYear> years,
});

const _daysInYear = 365.25;

/// [portfolio]'s metrics; null before it first held a share.
PortfolioMetrics? portfolioMetrics(PortfolioView portfolio) {
  final records = portfolio.records;
  if (records.isEmpty) return null;
  final first = records.first;
  final now = portfolio.now;
  final all = [...records, now];
  final days = now.day.number - first.day.number;
  final years = days / _daysInYear;
  final annualised = days >= 365;
  double annual(double total) =>
      annualised && total > -1 ? math.pow(1 + total, 1 / years) - 1 : total;

  var netInvested = first.value;
  var dividends = Money.zero;
  var twelveMonths = Money.zero;
  var thisYear = Money.zero;
  for (final record in all.skip(1)) {
    netInvested += record.paidIn - record.takenOut;
    dividends += record.dividends;
    if (record.day.number > now.day.number - 365) {
      twelveMonths += record.dividends;
    }
    if (record.day.date.year == now.day.date.year) {
      thisYear += record.dividends;
    }
  }
  final twr = now.growth / first.growth - 1;
  final b = portfolio.benchmark;
  final index = b == null ? null : _ratio(b, first, now);
  final irr = _irr(all);
  return (
    since: first.day,
    annualised: annualised,
    netInvested: netInvested,
    twr: twr,
    twrAnnual: annual(twr),
    irr: irr == null || annualised ? irr : math.pow(1 + irr, years) - 1,
    index: index,
    indexAnnual: index == null ? null : annual(index),
    dividendsTotal: dividends,
    dividendsYear: thisYear,
    dividendsTwelveMonths: twelveMonths,
    years: _years(all, b),
  );
}

/// How far benchmark [b] grew from [from] to [to]; null where a record
/// predates the exchange.
double? _ratio(int b, PortfolioRecordView from, PortfolioRecordView to) {
  if (b >= from.indices.length || b >= to.indices.length) return null;
  if (from.indices[b] <= 0) return null;
  return to.indices[b] / from.indices[b] - 1;
}

/// Each calendar year the portfolio was held, the latest first: from the
/// record at the end of the year before, or as it began, to the record at
/// the year's end, or the last close.
List<PortfolioYear> _years(List<PortfolioRecordView> all, int? b) {
  final years = <PortfolioYear>[];
  var start = all.first;
  var dividends = Money.zero;
  var net = Money.zero;
  for (final (k, record) in all.indexed.skip(1)) {
    dividends += record.dividends;
    net += record.paidIn - record.takenOut;
    final last = k == all.length - 1;
    final date = record.day.date;
    if (!last && !(date.month == 12 && date.day == 31)) continue;
    // The last close falls on a year's last day once a year: counted then.
    if (last && record.day == start.day) break;
    years.add((
      year: date.year,
      twr: record.growth / start.growth - 1,
      index: b == null ? null : _ratio(b, start, record),
      dividends: dividends,
      result: record.value - start.value - net + dividends,
    ));
    start = record;
    dividends = Money.zero;
    net = Money.zero;
  }
  return years.reversed.toList();
}

/// The yearly rate at which what went in, less what came out and the
/// dividends paid, and what the portfolio was worth as it began, are worth
/// what it is worth now; each record's flows counted at its day. Null
/// where no rate between -99% and 1,000% a year does.
double? _irr(List<PortfolioRecordView> all) {
  final first = all.first;
  final now = all.last;
  // Money the investor put in, signed as theirs: in is spent, out received.
  final flows = <(double, double)>[(0, first.value.cents.toDouble())];
  for (final record in all.skip(1)) {
    final net = record.paidIn - record.takenOut - record.dividends;
    if (net.cents == 0) continue;
    flows.add((
      (record.day.number - first.day.number) / _daysInYear,
      net.cents.toDouble(),
    ));
  }
  final end = (now.day.number - first.day.number) / _daysInYear;
  if (end <= 0) return null;
  // What a rate leaves: the worth now against every flow, grown to now.
  double gap(double rate) {
    var grown = 0.0;
    for (final (t, amount) in flows) {
      grown += amount * math.pow(1 + rate, end - t);
    }
    return now.value.cents - grown;
  }

  var low = -0.99;
  var high = 10.0;
  var atLow = gap(low);
  if (atLow.sign == gap(high).sign) return null;
  for (var k = 0; k < 200; k++) {
    final middle = (low + high) / 2;
    final atMiddle = gap(middle);
    if (atMiddle == 0) return middle;
    if (atMiddle.sign == atLow.sign) {
      low = middle;
      atLow = atMiddle;
    } else {
      high = middle;
    }
  }
  return (low + high) / 2;
}
