import '../../ledger_clock.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart' show Json, adminMs;

/// 登入紀錄的篩選條件。日期是帳本時區的整天。
class LoginFilter {
  const LoginFilter({this.email = '', this.failed = false, this.from, this.to});

  final String email;
  final bool failed;
  final DateTime? from, to;

  /// 用了幾個條件，兩個日期算一個。
  int get count => [
    email.isNotEmpty,
    failed,
    from != null || to != null,
  ].where((on) => on).length;

  bool keeps(Json log) {
    if (email.isNotEmpty && '${log['email'] ?? ''}' != email) return false;
    if (failed && !loginFailed(log)) return false;
    if (from == null && to == null) return true;
    final day = LedgerDate.dateOnly(clockTime(adminMs(log['loginAt'])));
    return !(from != null && day.isBefore(from!)) &&
        !(to != null && day.isAfter(to!));
  }
}

bool loginFailed(Json log) => log['isSuccess'] == false;

/// 舊紀錄沒有識別碼，伺服器用時間代替，這種不能刪。
bool canDeleteLogin(Json log) {
  final id = '${log['id'] ?? ''}';
  return id.isNotEmpty && !id.startsWith('ts:') && !id.startsWith('rid:');
}

/// 出現過的信箱，後面加上名稱，給篩選的選單用。
List<(String, String)> loginPeople(List<Json> logs) {
  final names = <String, String>{};
  for (final log in logs) {
    final email = '${log['email'] ?? ''}';
    if (email.isEmpty || (names[email] ?? '').isNotEmpty) continue;
    names[email] = '${log['displayName'] ?? ''}';
  }
  return [
    for (final email in names.keys.toList()..sort())
      (email, names[email]!.isEmpty ? email : '$email（${names[email]}）'),
  ];
}

/// 試算表會把 = + - @ 開頭的內容當成公式，裝置與名稱是別人能填的，所以前面加上單引號。
String _cell(Object? value) {
  final text = '${value ?? ''}';
  final safe = text.startsWith(RegExp(r'[=+\-@\t\r]')) ? "'$text" : text;
  return '"${safe.replaceAll('"', '""')}"';
}

/// 欄位與寫法和網頁匯出的相同。
String loginsCsv(List<Json> logs, String Function(num at) time) => [
  'loginAt,ipAddress,country,loginMethod,device,isSuccess,email,displayName',
  for (final log in logs)
    [
      time(adminMs(log['loginAt'])),
      log['ipAddress'],
      log['country'],
      log['loginMethod'],
      log['device'],
      log['isSuccess'] == true ? 'true' : 'false',
      log['email'],
      log['displayName'],
    ].map(_cell).join(','),
].join('\n');
