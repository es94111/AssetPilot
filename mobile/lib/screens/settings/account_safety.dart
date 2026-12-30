import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import 'settings_feed.dart';

/// 剩幾組以下就提醒換一批。和網頁的 `safety.ts` 同一套規則。
const fewCodes = 2;

enum Safety { none, risk, noCodes, low, single, good }

extension SafetyLevel on Safety {
  bool get fine => this == Safety.good || this == Safety.single;

  /// 設定首頁右邊的短句。
  String get short => switch (this) {
    Safety.good => trKey('uiSettingsHomeSafetyGood'),
    Safety.single => trKey('uiSettingsHomeSafetySingle'),
    Safety.low => trKey('uiSettingsHomeSafetyLow'),
    Safety.noCodes => trKey('uiSettingsHomeSafetyNoCodes'),
    Safety.risk => trKey('uiSettingsHomeSafetyRisk'),
    Safety.none => trKey('uiSettingsHomeSafetyNone'),
  };

  bool get needsPasskey =>
      this == Safety.none || this == Safety.risk || this == Safety.single;

  bool get needsCodes =>
      this == Safety.risk || this == Safety.noCodes || this == Safety.low;
}

/// 用一句話回答「現在安不安全」：先看進不進得來，再看救不救得回來。
Safety judgeSafety(int methods, int codes) => methods == 0
    ? Safety.none
    : codes == 0
    ? (methods == 1 ? Safety.risk : Safety.noCodes)
    : codes <= fewCodes
    ? Safety.low
    : methods == 1
    ? Safety.single
    : Safety.good;

/// 復原碼還剩幾組。
typedef CodeStatus = ({bool generated, int remaining, int total, num? at});

/// 網站開放哪些登入方式。
typedef LoginOptions = ({bool google, bool apple, bool appleNative});

/// 帳號與安全的每一塊資料，各自讀取。設定首頁也用它判斷安不安全。
class AccountFeeds {
  final _api = ApiClient.instance;

  late final me = Feed(() async => AppUser.fromJson(await _api.me()));

  late final passkeys = Feed(
    () async => [
      for (final row in await _api.passkeys())
        Passkey.fromJson((row as Map).cast<String, dynamic>()),
    ],
  );

  late final codes = Feed<CodeStatus>(() async {
    final reply = await _api.recoveryCodes();
    return (
      generated: reply['generated'] == true,
      remaining: (reply['remaining'] as num).toInt(),
      total: (reply['total'] as num? ?? 0).toInt(),
      at: reply['createdAt'] as num?,
    );
  });

  /// 網站沒有開放的，綁定了也不能登入，伺服器同樣不算。
  late final options = Feed<LoginOptions>(() async {
    final reply = await _api.config();
    bool given(String key) => '${reply[key] ?? ''}'.isNotEmpty;
    return (
      google: reply['googleCodeFlow'] == true && given('googleClientId'),
      apple: reply['appleEnabled'] == true || reply['appleWebEnabled'] == true,
      appleNative: reply['appleEnabled'] == true && given('appleClientId'),
    );
  });

  late final sessions = Feed(() async {
    final rows = [
      for (final row in await _api.sessions())
        LoginSession.fromJson((row as Map).cast<String, dynamic>()),
    ];
    // 這一台排最前面，其餘由新到舊。
    return rows..sort(
      (a, b) => a.current != b.current
          ? (a.current ? -1 : 1)
          : b.loginAt.compareTo(a.loginAt),
    );
  });

  List<Feed<Object?>> get safetyFeeds => [me, passkeys, codes, options];
  List<Feed<Object?>> get all => [...safetyFeeds, sessions];

  /// 真的能登入的方式有幾種：每一把 Passkey 算一種。少讀到一樣就是 null，不猜。
  int? get methods {
    final user = me.data, keys = passkeys.data, open = options.data;
    if (user == null || keys == null || open == null) return null;
    return (user.googleLinked && open.google ? 1 : 0) +
        (user.appleLinked && open.apple ? 1 : 0) +
        keys.length;
  }

  Safety? get safety {
    final count = methods, left = codes.data?.remaining;
    return count == null || left == null ? null : judgeSafety(count, left);
  }

  bool get safetyFailed => safetyFeeds.any((feed) => feed.error != null);

  void dispose() {
    for (final feed in all) {
      feed.dispose();
    }
  }
}
