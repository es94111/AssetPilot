import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../api/insight_api.dart';
import '../../../api_client.dart';
import '../../plan/plan_source.dart';
import '../../reports/report_model.dart';
import '../../transactions/tx_filter.dart' show txToday;
import 'report.dart';

/// 看哪個市場、哪一段、換算成哪一種幣別（空字串是不換算）。
@immutable
class PerformanceQuery {
  const PerformanceQuery(this.market, this.period, this.range, this.currency);

  final String market;
  final PerformancePeriod period;
  final ReportRange range;
  final String currency;

  @override
  bool operator ==(Object other) =>
      other is PerformanceQuery &&
      other.market == market &&
      other.period == period &&
      other.range == range &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(market, period, range, currency);
}

typedef PerformanceView = ({PerformanceQuery query, PerformanceReport report});

/// 換條件時舊的先留著，連同它自己的期間，數字和標題才不會對不起來。
class PerformanceSource extends PlanSource<PerformanceView> {
  String _market = 'TW', _currency = '';
  PerformancePeriod _period = PerformancePeriod.y1;
  ReportRange? _custom;

  /// 重新讀取時先沿用上一次的選項，選單才不會變。
  List<String> currencies = const ['TWD', 'USD'];

  String get today => isoDay(txToday());
  String get market => _market;
  String get currency => _currency;
  PerformancePeriod get period => _period;
  ReportRange get range => _period == PerformancePeriod.custom
      ? _custom ?? performanceRange(_period, today)
      : performanceRange(_period, today);
  PerformanceQuery get query =>
      PerformanceQuery(_market, _period, range, _currency);

  /// 畫面上的還是換條件以前的內容。
  bool get stale => data != null && data!.query != query;

  /// 換了條件卻讀不到：舊的內容不是要看的，不能留著。
  bool get failed => error != null && (data == null || stale);

  /// 畫面上可以用的內容，讀不到時是 null。
  PerformanceView? get view => failed ? null : data;

  void show({
    String? market,
    PerformancePeriod? period,
    ReportRange? range,
    String? currency,
  }) {
    final before = query;
    _market = market ?? _market;
    _currency = currency ?? _currency;
    if (period != null) {
      _period = period;
      _custom = range;
    }
    if (query == before) return;
    error = null;
    unawaited(load());
  }

  @override
  Future<PerformanceView> fetch() async {
    final query = this.query;
    try {
      final report = PerformanceReport.fromJson(
        await api.stockPerformance(
          market: query.market,
          from: query.range.from,
          to: query.range.to,
          currency: query.currency,
        ),
      );
      if (report.currencies.isNotEmpty) currencies = report.currencies;
      return (query: query, report: report);
    } on ApiException catch (e) {
      // 沒有權限或帳本已經不在，之前的內容也不能再看。
      if (const [401, 403, 404].contains(e.statusCode)) data = null;
      rethrow;
    }
  }
}
