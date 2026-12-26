import '../../../api/connect_api.dart';
import '../../../l10n.dart';
import '../../../ledger_clock.dart';

/// 測試時可以固定現在幾點。
DateTime Function() connectNow = DateTime.now;

String _two(int value) => value.toString().padLeft(2, '0');

/// 今天寫時間，今年寫月日加時間，更早或更晚的寫完整日期。用帳本的時區。
String connectWhen(DateTime at) {
  final then = LedgerClock.at(at), now = LedgerClock.at(connectNow());
  if (then.year != now.year) return '${then.year}/${then.month}/${then.day}';
  final time = '${_two(then.hour)}:${_two(then.minute)}';
  return LedgerDate.dateOnly(then) == LedgerDate.dateOnly(now)
      ? '${trKey('uiCoreToday')} $time'
      : '${then.month}/${then.day} $time';
}

/// 用不到時間的日期，例如到期日。
String connectDay(DateTime at) {
  final day = LedgerClock.at(at);
  return '${day.year}/${day.month}/${day.day}';
}

String usedWords(DateTime? at) => at == null
    ? trKey('uiApiNeverUsed')
    : trKey('uiApiLastUsedAt', {'time': connectWhen(at)});

/// 還有幾天到期，不到一天算 0。
int daysLeft(DateTime at) =>
    (at.difference(connectNow()).inMilliseconds / Duration.millisecondsPerDay)
        .floor();

/// 到期的說法。[soon] 是快到期、要留意。
({String text, bool soon}) expiryWords(DateTime? at) {
  if (at == null) return (text: trKey('uiApiNoExpiry'), soon: false);
  final days = daysLeft(at);
  if (days > 14) {
    return (
      text: trKey('uiApiExpiresOn', {'date': connectDay(at)}),
      soon: false,
    );
  }
  return (
    text: days < 1
        ? trKey('uiApiExpiresToday')
        : trKey('uiApiExpiresSoon', {'days': days}),
    soon: true,
  );
}

/// 已經不能用的那一列。
String pastWords(AccessKey item) {
  final expires = item.expiresAt;
  final reason = item.status == KeyStatus.expired && expires != null
      ? trKey('uiApiExpiredOn', {'date': connectDay(expires)})
      : trKey('uiApiRevoked');
  return '$reason・${usedWords(item.lastUsedAt)}';
}

/// 一個可以勾選的項目：送給伺服器的值、文字的鍵。
typedef ConnectOption = (String, String);

/// 勾選或取消，順序固定照 [all]，和伺服器列出的相同。
List<String> toggleOption(
  List<String> selected,
  String value,
  List<ConnectOption> all,
) => [
  for (final (item, _) in all)
    if (selected.contains(item) != (item == value)) item,
];

/// 只留認得的，順序照 [all]。
List<String> knownOptions(List<String> values, List<ConnectOption> all) => [
  for (final (item, _) in all)
    if (values.contains(item)) item,
];

/// 認得的項目的名稱。
List<String> optionNames(List<String> values, List<ConnectOption> all) => [
  for (final (item, name) in all)
    if (values.contains(item)) trKey(name),
];
