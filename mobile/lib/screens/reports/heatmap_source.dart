import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api/insight_api.dart';
import '../../api_client.dart';
import '../plan/plan_source.dart';
import '../transactions/tx_filter.dart' show txToday;
import 'report_data.dart';
import 'report_model.dart';

/// 最近一年：結束於今天，從 52 週前那一週的星期一開始。和網頁的
/// `lib/reportHeatmap.ts` 相同。
ReportRange rollingYear(String today) {
  final day = dayOf(addDays(today, -52 * 7));
  return ReportRange(addDays(isoDay(day), 1 - day.weekday), today);
}

/// 可以選的年份，今年和前四年。
List<int> heatmapYears(String today) {
  final year = dayOf(today).year;
  return [for (var i = 0; i < 5; i++) year - i];
}

/// 一次讀到的一整年。範圍、幣別和資料一起放，才不會對不起來。
@immutable
class HeatmapView {
  const HeatmapView({
    required this.year,
    required this.range,
    required this.currency,
    required this.today,
    required this.expense,
    required this.income,
  });

  final int year;
  final ReportRange range;
  final String currency, today;
  final ReportData expense, income;
}

class HeatmapSource extends PlanSource<HeatmapView> {
  HeatmapSource(this._currency);

  /// [year] 是這個值時看最近一年。
  static const rolling = 0;

  int _year = rolling;
  String _currency;

  /// 重新讀取時先沿用上一次的選項。
  List<String> currencies = const [];

  String get today => isoDay(txToday());
  String get currency => _currency;

  /// 跨年或換帳本時區後，超出可選年份就回到最近一年。
  int get year => heatmapYears(today).contains(_year) ? _year : rolling;

  ReportRange get range {
    final today = this.today, year = this.year;
    if (year == rolling) return rollingYear(today);
    final last = '$year-12-31';
    // 今年只算到今天。
    return ReportRange('$year-01-01', last.compareTo(today) > 0 ? today : last);
  }

  /// 換範圍或幣別：之前的圖不是要看的，先拿掉。
  void show({int? year, String? currency}) {
    if ((year ?? _year) == _year && (currency ?? _currency) == _currency) {
      return;
    }
    _year = year ?? _year;
    _currency = currency ?? _currency;
    reset();
  }

  @override
  Future<HeatmapView> fetch() async {
    final year = this.year, range = this.range, today = this.today;
    final currency = _currency;
    Future<ReportData> read(ReportKind kind) async => ReportData.fromJson(
      await api.reportIn(
        type: kind.name,
        from: range.from,
        to: range.to,
        currency: currency,
      ),
    );
    try {
      final [expense, income] = await Future.wait([
        read(ReportKind.expense),
        read(ReportKind.income),
      ]);
      if (expense.currencies.isNotEmpty) currencies = expense.currencies;
      return HeatmapView(
        year: year,
        range: range,
        currency: currency,
        today: today,
        expense: expense,
        income: income,
      );
    } on ApiException catch (e) {
      // 沒有權限或帳本已經不在，之前的內容也不能再看。
      if (const [401, 403, 404].contains(e.statusCode)) data = null;
      rethrow;
    }
  }
}
