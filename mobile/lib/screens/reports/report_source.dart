import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api/insight_api.dart';
import '../../api_client.dart';
import '../plan/plan_source.dart';
import '../transactions/tx_filter.dart' show txToday;
import 'report_currency.dart';
import 'report_data.dart';
import 'report_model.dart';

/// 看哪一段、支出還是收入、用哪一種幣別。
@immutable
class ReportQuery {
  const ReportQuery(this.kind, this.period, this.range, this.currency);

  final ReportKind kind;
  final ReportPeriod period;
  final ReportRange range;
  final String currency;

  @override
  bool operator ==(Object other) =>
      other is ReportQuery &&
      other.kind == kind &&
      other.period == period &&
      other.range == range &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(kind, period, range, currency);
}

/// 一次讀到的報表。換條件時舊的先留著，連同它自己的期間，數字和標題才不會
/// 對不起來。
@immutable
class ReportView {
  const ReportView(this.query, this.data, this.aligned, this.today);

  final ReportQuery query;
  final ReportData data;

  /// 只算到比較的那一天為止的本期。沒有先記好的收支時就是 [data]；讀不到時是
  /// null，那時不寫是哪一類造成的。
  final ReportData? aligned;
  final String today;

  ReportKind get kind => query.kind;
  ReportRange get range => query.range;
  String get currency => query.currency;
}

class ReportSource extends PlanSource<ReportView> {
  ReportSource([ReportRange? initial]) {
    if (initial != null) {
      final step = namedPeriod(initial, today);
      _period = step.period;
      _custom = step.range;
    }
  }

  ReportKind _kind = ReportKind.expense;
  ReportPeriod _period = ReportPeriod.thisMonth;
  ReportRange? _custom;
  String _currency = reportCurrency;

  /// 重新讀取時先沿用上一次的選項，選單才不會只剩一種幣別。
  List<String> currencies = const [];

  /// 每日或每月。沒有自己選過時由期間決定。
  bool? _monthly;

  String get today => isoDay(txToday());
  ReportKind get kind => _kind;
  ReportPeriod get period => _period;
  String get currency => _currency;
  ReportRange get range => _period == ReportPeriod.custom && _custom != null
      ? _custom!
      : periodRange(_period, today);
  ReportQuery get query => ReportQuery(_kind, _period, range, _currency);

  bool get monthly =>
      _monthly ?? monthlyByDefault((data?.query ?? query).range, today);
  set monthly(bool value) {
    _monthly = value;
    changed();
  }

  /// 畫面上的還是換條件以前的內容。
  bool get stale => data != null && data!.query != query;

  /// 換了條件卻讀不到：舊的內容不是要看的，不能留著。
  bool get failed => error != null && (data == null || stale);

  void show({
    ReportKind? kind,
    ReportPeriod? period,
    ReportRange? range,
    String? currency,
  }) {
    _kind = kind ?? _kind;
    _currency = currency ?? _currency;
    if (period != null) {
      _period = period;
      _custom = range;
      _monthly = null;
    }
    error = null;
    unawaited(load());
  }

  Future<ReportData> _read(
    ReportQuery query,
    String to, {
    bool compare = false,
  }) async => ReportData.fromJson(
    await api.reportIn(
      type: query.kind.name,
      from: query.range.from,
      to: to,
      currency: query.currency,
      compare: compare,
    ),
  );

  @override
  Future<ReportView> fetch() async {
    final query = this.query, today = this.today, range = query.range;
    try {
      final data = await _read(query, range.to, compare: true);
      final through = data.comparison?.through;
      ReportData? aligned = data;
      if (through != null && data.recordedAfter(range, through)) {
        try {
          aligned = await _read(query, through);
        } catch (_) {
          aligned = null;
        }
      }
      if (data.currencies.isNotEmpty) currencies = data.currencies;
      return ReportView(query, data, aligned, today);
    } on ApiException catch (e) {
      // 沒有權限或帳本已經不在，之前的內容也不能再看。
      if (const [401, 403, 404].contains(e.statusCode)) data = null;
      rethrow;
    }
  }
}
