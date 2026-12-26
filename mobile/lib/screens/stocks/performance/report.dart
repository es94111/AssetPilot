import 'package:flutter/foundation.dart';

import '../../reports/report_model.dart';
import '../invest_models.dart' show jsonNumber, jsonText;

/// 績效頁的期間與結論，和網頁的 `components/features/stocks/performance/report.ts`
/// 相同，兩邊用同一組例子測試。數字全部是伺服器算的，這裡只決定怎麼說。

/// 四捨五入，剛好一半時和 JavaScript 的 `Math.round` 一樣往大的那邊。
int jsRound(num value) => (value + .5).floor();

/// `0.0312` → `3.12`。
num? ratioPercent(num? ratio) =>
    ratio == null ? null : jsRound(ratio * 10000) / 100;

// ── 期間 ────────────────────────────────────────────────────────

enum PerformancePeriod { m1, m3, m6, ytd, y1, y3, custom }

/// 一個選項代表哪幾天，到今天為止。自訂的期間另外存，不從這裡算。
ReportRange performanceRange(PerformancePeriod period, String today) =>
    ReportRange(switch (period) {
      PerformancePeriod.ytd => '${today.substring(0, 4)}-01-01',
      PerformancePeriod.m1 => addDays(today, -30),
      PerformancePeriod.m3 => addDays(today, -90),
      PerformancePeriod.m6 => addDays(today, -180),
      PerformancePeriod.y3 => addDays(today, -1095),
      PerformancePeriod.y1 || PerformancePeriod.custom => addDays(today, -365),
    }, today);

/// 伺服器最多一次算 3 年。
const performanceMaxDays = 1096;

enum RangeProblem { reversed, long }

RangeProblem? checkRange(ReportRange range) {
  if (range.from.compareTo(range.to) > 0) return RangeProblem.reversed;
  return daysFrom(range.from, range.to) > performanceMaxDays
      ? RangeProblem.long
      : null;
}

// ── 伺服器的回應 ────────────────────────────────────────────────

typedef PerformanceFlow = ({
  String date,
  String stockId,
  String symbol,

  /// buy、sell 或 dividend。
  String kind,

  /// 投入是 true，拿回是 false。
  bool incoming,
  num? amount,
});

/// 這段期間的賺賠。伺服器用文字傳小數，不知道的是 null，不會變成 0。
@immutable
class PerformanceSummary {
  const PerformanceSummary(this._json);

  final Map<String, dynamic> _json;

  num? get startValue => jsonNumber(_json['startValue']);
  num? get endValue => jsonNumber(_json['endValue']);
  num? get contributions => jsonNumber(_json['contributions']);
  num? get withdrawals => jsonNumber(_json['withdrawals']);
  num? get netFlow => jsonNumber(_json['netFlow']);
  num? get totalGain => jsonNumber(_json['totalGain']);
  num? get realized => jsonNumber(_json['realizedPl']);
  num? get unrealizedChange => jsonNumber(_json['unrealizedChange']);
  num? get dividends => jsonNumber(_json['dividends']);
  num? get feesAndTaxes => jsonNumber(_json['feesAndTaxes']);
}

/// 大盤：台股是 0050，美股是 SPY。
typedef Benchmark = ({
  String symbol,
  bool available,
  String reason,
  num? gain,
  num? difference,
});

/// 換算成別的幣別。沒有匯率時 [total] 是 null。
typedef Converted = ({String currency, bool available, num? total});

@immutable
class PerformanceReport {
  const PerformanceReport({
    required this.currency,
    required this.summary,
    required this.xirr,
    required this.twr,
    required this.twrIncomplete,
    required this.benchmark,
    required this.dates,
    required this.values,
    required this.netContributions,
    required this.flows,
    required this.missing,
    required this.converted,
    required this.currencies,
  });

  /// 收到的不是績效（例如維護中的網頁）時丟出 [FormatException]。
  factory PerformanceReport.fromJson(Object? json) {
    if (json is! Map ||
        json['summary'] is! Map ||
        json['trend'] is! List ||
        json['currency'] is! String) {
      throw const FormatException('unexpected performance report');
    }
    Map<String, dynamic>? map(Object? value) =>
        value is Map ? value.cast<String, dynamic>() : null;
    List<Map<String, dynamic>> rows(Object? value) => [
      if (value is List)
        for (final row in value) ?map(row),
    ];
    final xirr = map(json['xirr']), twr = map(json['twr']);
    final benchmark = map(json['benchmark']), fx = map(json['fx']);
    final trend = rows(json['trend']);
    final currencies = json['availableCurrencies'];
    return PerformanceReport(
      currency: json['currency'] as String,
      summary: PerformanceSummary(map(json['summary'])!),
      xirr: xirr?['status'] == 'ok' ? jsonNumber(xirr!['rate']) : null,
      twr: jsonNumber(twr?['twr']),
      twrIncomplete: twr?['status'] == 'incomplete',
      benchmark: benchmark == null
          ? null
          : (
              symbol: jsonText(map(benchmark['meta'])?['symbol']),
              available: benchmark['available'] == true,
              reason: jsonText(benchmark['reason']),
              gain: jsonNumber(benchmark['return']),
              difference: jsonNumber(benchmark['difference']),
            ),
      dates: [for (final point in trend) jsonText(point['date'])],
      values: [for (final point in trend) jsonNumber(point['marketValue'])],
      netContributions: [
        for (final point in trend) jsonNumber(point['netContributions']),
      ],
      flows: [
        for (final flow in rows(json['flows']))
          (
            date: jsonText(flow['date']),
            stockId: jsonText(flow['stockId']),
            symbol: jsonText(flow['symbol']),
            kind: jsonText(flow['kind']),
            incoming: flow['direction'] == 'in',
            amount: jsonNumber(flow['amount']),
          ),
      ],
      missing: [
        for (final row in rows(json['missingPrices']))
          (symbol: jsonText(row['symbol']), date: jsonText(row['date'])),
      ],
      converted: fx == null
          ? null
          : (
              currency: jsonText(fx['baseCurrency']),
              available: fx['status'] != 'unavailable',
              total: fx['status'] == 'ok' && map(fx['summary']) != null
                  ? PerformanceSummary(map(fx['summary'])!).totalGain
                  : null,
            ),
      currencies: [
        if (currencies is List)
          for (final code in currencies) '$code',
      ],
    );
  }

  final String currency;
  final PerformanceSummary summary;

  /// 0.0312 是 3.12%。算不出來是 null。
  final num? xirr, twr;

  /// 缺了幾天的收盤價，[twr] 只算得出一部分。
  final bool twrIncomplete;
  final Benchmark? benchmark;

  /// 走勢，三個一樣長。
  final List<String> dates;
  final List<num?> values, netContributions;

  /// 每一筆進出，舊的在前。
  final List<PerformanceFlow> flows;
  final List<({String symbol, String date})> missing;
  final Converted? converted;
  final List<String> currencies;

  /// 走勢圖的「投入的錢」。伺服器從這段期間的 0 開始，加上開始那天的市值，兩條線的
  /// 差距才會剛好是這段期間的賺賠。
  List<num?> get paidIn {
    final start = summary.startValue ?? 0;
    return [
      for (final net in netContributions)
        net == null ? null : jsRound((net + start) * 100) / 100,
    ];
  }

  /// 知道開始的市值，兩條線的差距才會是賺賠。
  bool get paidInExact => summary.startValue != null;

  Verdict get verdict {
    final benchmark = this.benchmark;
    final gap = benchmark != null && benchmark.available
        ? ratioPercent(benchmark.difference)
        : null;
    if (gap != null) {
      final points = jsRound(gap.abs() * 10) / 10;
      return (
        kind: points == 0
            ? VerdictKind.same
            : gap > 0
            ? VerdictKind.more
            : VerdictKind.less,
        value: points,
      );
    }
    final gain = summary.totalGain;
    return gain == null
        ? (kind: VerdictKind.unknown, value: 0)
        : (kind: VerdictKind.alone, value: gain);
  }
}

enum VerdictKind {
  /// 比大盤多或少幾個百分點。
  more,
  less,
  same,

  /// 沒有大盤可以比，只說自己賺賠多少。
  alone,
  unknown,
}

/// 頁首的一句話：先看和大盤差多少，沒有的話只說賺賠。
typedef Verdict = ({VerdictKind kind, num value});
