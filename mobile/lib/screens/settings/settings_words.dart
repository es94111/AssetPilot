import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../plan/plan_dates.dart' show daysBetween;
import '../plan/plan_words.dart' show planSoon;

String _two(int value) => value.toString().padLeft(2, '0');

/// 今天、昨天、12 月 3 日，不同年的加上年份。
String dayWords(DateTime date) {
  final today = LedgerClock.today();
  final day = LedgerDate.dateOnly(date);
  if (day == today) return trKey('uiCoreToday');
  if (day == DateTime(today.year, today.month, today.day - 1)) {
    return trKey('uiCoreYesterday');
  }
  return dateWords(day);
}

/// 只有日期。伺服器只給世界標準時間日期的地方用這個，不寫「今天」「昨天」。
String dateWords(DateTime day) {
  final parts = {'year': day.year, 'month': day.month, 'day': day.day};
  return day.year == LedgerClock.today().year
      ? trKey('uiPlanDay', parts)
      : trKey('uiPlanDayYear', parts);
}

DateTime clockTime(num at) =>
    LedgerClock.at(DateTime.fromMillisecondsSinceEpoch(at.toInt()));

/// 帳本時區的日期和時間：今天 14:32、12 月 3 日 09:05。
String whenWords(num at) {
  if (at <= 0) return '—';
  final time = clockTime(at);
  return trKey('uiSettingsWhen', {
    'day': dayWords(time),
    'time': '${_two(time.hour)}:${_two(time.minute)}',
  });
}

/// 還沒到的期限：今天 14:32、明天 09:05、1 月 7 日 14:32。跨年也不寫年份。
/// 和網頁 `useWhen()` 的 `until` 相同。
String untilWords(num at) {
  if (at <= 0) return '—';
  final time = clockTime(at), today = LedgerClock.today();
  final day = LedgerDate.dateOnly(time);
  return trKey('uiSettingsWhen', {
    'day': switch (daysBetween(today, day)) {
      0 => trKey('uiCoreToday'),
      1 => trKey('uiAppHomeTomorrow'),
      _ => planSoon(day, today),
    },
    'time': '${_two(time.hour)}:${_two(time.minute)}',
  });
}

/// 要看到秒的地方：2026/12/24 09:05:03。
String exactWords(num at) {
  if (at <= 0) return '—';
  final time = clockTime(at);
  final second = DateTime.fromMillisecondsSinceEpoch(at.toInt()).second;
  return '${time.year}/${_two(time.month)}/${_two(time.day)} '
      '${_two(time.hour)}:${_two(time.minute)}:${_two(second)}';
}

/// 登入紀錄的方式，接在「用」後面。專有名詞直接顯示。
String loginMethodWords(String method) {
  if (method == 'password') return trKey('uiSettingsLoginsPassword');
  if (method.contains('recovery')) return trKey('uiSettingsLoginsRecovery');
  return ' ${switch (method) {
    'google' => 'Google',
    'passkey' => 'Passkey',
    'apple' => 'Apple',
    'line' => 'LINE',
    _ => method,
  }}';
}

/// 兩個字母的國家代碼換成中文。表裡沒有的寫代碼，內部網路與不知道的是空字串。
String countryWords(String code) {
  if (!RegExp(r'^[A-Z]{2}$').hasMatch(code) || code == 'XX' || code == 'ZZ') {
    return '';
  }
  for (final pair in trKey('uiAppSettingsCountries').split(',')) {
    if (pair.startsWith('$code=')) return pair.substring(3);
  }
  return code;
}
