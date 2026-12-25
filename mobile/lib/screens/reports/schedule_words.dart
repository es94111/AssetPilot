import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import 'report_model.dart' show isoDay;
import 'report_words.dart' show fullDay;

/// 定期寄送共用的句子。

String clockText(int hour, int minute) =>
    '${'$hour'.padLeft(2, '0')}:${'$minute'.padLeft(2, '0')}';

/// 伺服器的 0 是星期日。
String weekdayName(int weekday) =>
    trKey('uiAppWeekdays').split(',')[(weekday + 6) % 7];

/// 「每月 1 日 09:00」。
String sendWhen(ReportSchedule item) {
  final time = clockText(item.hour, item.minute);
  return switch (item.freq) {
    'daily' => trKey('uiAppSendDaily', {'time': time}),
    'weekly' => trKey('uiAppSendWeekly', {
      'weekday': weekdayName(item.weekday),
      'time': time,
    }),
    _ when item.dayOfMonth == 0 => trKey('uiAppSendMonthEnd', {'time': time}),
    _ => trKey('uiAppSendMonthly', {'day': item.dayOfMonth, 'time': time}),
  };
}

/// 信裡是哪一段期間。
String sendWhat(String freq) => trKey(switch (freq) {
  'daily' => 'uiAppSendDailyWhat',
  'weekly' => 'uiAppSendWeeklyWhat',
  _ => 'uiAppSendMonthlyWhat',
});

/// 上次沒寄成的原因，寄成功或還沒寄過時是 null。伺服器把結果寫成
/// `時間 觸發來源：內容`，失敗時最後另外寫錯誤。
String? sendProblem(ReportSchedule item) {
  final start = item.lastSummary.indexOf('：');
  if (start < 0) return null;
  final text = item.lastSummary.substring(start + 1);
  if (text.startsWith('Email 成功') ||
      text.startsWith('寄送中') ||
      text.startsWith('本月份已寄送過')) {
    return null;
  }
  // 括號裡是給管理員看的細節。
  return text
      .split(' | ')
      .first
      .replaceFirst(RegExp('^Email 失敗：'), '')
      .replaceAll(RegExp('（[^）]*）'), '')
      .trim();
}

/// 「上次寄出 12/1 週二 09:03」「還沒寄過」。
String sendLast(ReportSchedule item) {
  if (item.lastRun <= 0) return trKey('uiAppSendNever');
  final at = LedgerClock.at(
    DateTime.fromMillisecondsSinceEpoch(item.lastRun.toInt()),
  );
  final day = fullDay(isoDay(at), isoDay(LedgerClock.today()));
  return trKey('uiAppSendLast', {
    'time': '$day ${clockText(at.hour, at.minute)}',
  });
}
