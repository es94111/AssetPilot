import '../../l10n.dart';
import '../reports/schedule_words.dart' show clockText;
import 'admin_attention.dart' show Json;
import 'stocks_section.dart' show summaryBody;

/// 報表寄送的句子，和網頁的 `admin/service/Reports.tsx` 相同。

int _number(Object? value) => value is num ? value.toInt() : 0;

/// 星期幾，0 是星期日，和伺服器相同。
String reportWeekday(int day) => switch (day) {
  0 => trKey('uiAdminWeekday0'),
  1 => trKey('uiAdminWeekday1'),
  2 => trKey('uiAdminWeekday2'),
  3 => trKey('uiAdminWeekday3'),
  4 => trKey('uiAdminWeekday4'),
  5 => trKey('uiAdminWeekday5'),
  _ => trKey('uiAdminWeekday6'),
};

/// 「每天 09:00」「每星期一 09:00」「每月最後一天 09:00」。
String reportWhen(Json item) {
  final time = clockText(_number(item['hour']), _number(item['minute']));
  final day = _number(item['dayOfMonth']);
  return switch (item['freq']) {
    'weekly' => trKey('uiAdminReportsWeekly', {
      'day': reportWeekday(_number(item['weekday'])),
      'time': time,
    }),
    'monthly' when day == 0 => trKey('uiAdminReportsMonthEnd', {'time': time}),
    'monthly' => trKey('uiAdminReportsMonthly', {'day': day, 'time': time}),
    _ => trKey('uiAdminReportsDaily', {'time': time}),
  };
}

/// 以前用別的方式寄的，要先改用 Email 才會寄。
String reportState(Json item) => trKey(
  item['notifyEmail'] != true
      ? 'uiAdminReportsOldChannel'
      : item['enabled'] == true
      ? 'uiAdminReportsOn'
      : 'uiAdminReportsPaused',
);

String reportLast(Json item) {
  final summary = '${item['lastSummary'] ?? ''}';
  return summary.isEmpty
      ? trKey('uiAdminReportsNeverSent')
      // 伺服器用「|」隔開失敗的原因，分行比較好讀。
      : summaryBody(summary).replaceAll(' | ', '\n');
}

/// 上次有沒有失敗。摘要是伺服器寫的一句話，規則和後台首頁相同。
bool reportFailed(Json item) =>
    RegExp('錯誤：|寄送失敗|更新失敗').hasMatch('${item['lastSummary'] ?? ''}');

/// 兩份的收件人和時間是不是一樣。每週才比星期，每月才比日期。
bool sameReport(Json a, Json b) =>
    a['userId'] == b['userId'] &&
    a['freq'] == b['freq'] &&
    _number(a['hour']) == _number(b['hour']) &&
    _number(a['minute']) == _number(b['minute']) &&
    (a['freq'] != 'weekly' || a['weekday'] == b['weekday']) &&
    (a['freq'] != 'monthly' || a['dayOfMonth'] == b['dayOfMonth']);
