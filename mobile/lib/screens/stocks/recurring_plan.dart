import '../../ledger_clock.dart';
import 'invest_models.dart';

enum PlanFrequency { daily, weekly, monthly, yearly }

/// 一個定期定額。
class RecurringPlan {
  RecurringPlan.fromJson(Json json)
    : id = jsonText(json['id']),
      stockId = jsonText(json['stockId'] ?? json['stock_id']),
      symbol = jsonText(json['symbol']),
      name = jsonText(json['stockName'] ?? json['stock_name']),
      currency = jsonText(json['currency'] ?? 'TWD'),
      amount = jsonNumber(json['amount']) ?? 0,
      frequency = PlanFrequency.values.firstWhere(
        (f) => f.name == json['frequency'],
        orElse: () => PlanFrequency.monthly,
      ),
      startDate = jsonText(json['startDate'] ?? json['start_date']),
      lastGenerated = jsonText(json['lastGenerated'] ?? json['last_generated']),
      lastBought = jsonText(json['lastBoughtDate']),
      accountId = jsonText(json['accountId'] ?? json['account_id']),
      note = jsonText(json['note']),
      active = jsonFlag(json['isActive'] ?? json['is_active']),
      stopReason = jsonText(json['stopReason']),
      stopSince = jsonText(json['stopSince']);

  final String id, stockId, symbol, name, currency, accountId, note;
  final num amount;
  final PlanFrequency frequency;
  final String startDate, lastGenerated, lastBought;
  final bool active;

  /// 沒有買進的原因：account、waiting、amount、skipped、noPrice，沒有問題時是空的。
  final String stopReason, stopSince;

  /// 可以修改的內容，用來看打開之後有沒有在別的地方改過。
  late final String content = [
    stockId,
    amount,
    frequency.name,
    startDate,
    accountId,
    note,
  ].join('\n');

  /// 下一次扣款的日子。遇到休市會延到下一個交易日。
  DateTime? get next => nextPlanDate(
    lastGenerated: lastGenerated,
    startDate: startDate,
    frequency: frequency,
  );
}

/// 和伺服器 `stockapi/calendar.go` 的 `nextDate` 相同：還沒扣過是開始日，之後照週期
/// 往後推，月底沒有那一天時用月底。
DateTime? nextPlanDate({
  required String lastGenerated,
  required String startDate,
  required PlanFrequency frequency,
}) {
  final start = DateTime.tryParse(startDate);
  if (start == null) return null;
  final last = DateTime.tryParse(lastGenerated);
  if (last == null) return LedgerDate.dateOnly(start);
  final next = switch (frequency) {
    PlanFrequency.daily => DateTime(last.year, last.month, last.day + 1),
    // 下一週（星期一開始）和開始日同一個星期幾。
    PlanFrequency.weekly => DateTime(
      last.year,
      last.month,
      last.day - last.weekday + 7 + start.weekday,
    ),
    PlanFrequency.monthly => _clamped(last.year, last.month + 1, start.day),
    PlanFrequency.yearly => _clamped(last.year + 1, start.month, start.day),
  };
  return next.isBefore(start) ? LedgerDate.dateOnly(start) : next;
}

DateTime _clamped(int year, int month, int day) {
  final end = DateTime(year, month + 1, 0);
  return day < end.day ? DateTime(end.year, end.month, day) : end;
}
