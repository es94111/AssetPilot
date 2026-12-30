/// 帳本邀請的網址。信裡的由 `server/internal/ledger/invitations.go` 產生，
/// 擁有者自己傳的帶 `invited=1`，沒有權杖。
///
/// 主機固定是官方站，和 `ApiClient.defaultBaseUrl` 相同。Android 的 intent-filter、
/// iPhone 的 entitlements 與 `ios/Runner/DeepLinkQueue.swift` 也寫著同一組，
/// `tests/lib/universalLinks.test.ts` 會核對。
const inviteHost = 'asset.shao.one', invitePath = '/settings/ledgers';

/// 擁有者自己傳給對方的網址。沒有權杖，轉傳出去也不會讓別人進來。
/// `openExternalBrowser` 讓 LINE 改用手機的瀏覽器打開，在 LINE 裡面登不進去。
const inviteUrl =
    'https://$inviteHost$invitePath?invited=1&openExternalBrowser=1';

final _token = RegExp(r'^[a-f0-9]{64}$', caseSensitive: false);

/// 權杖是完整的。被信箱軟體切斷的不用問伺服器，一定不對。
bool isInviteToken(String token) => _token.hasMatch(token);

/// 把邀請的網址換成 App 自己的格式，其他的原樣交回。
///
/// - `?invite=<64 位十六進位>` → `assetpilot://ledger/invite?token=…`，信裡的那一份。
/// - `?invited=1` → `assetpilot://ledger/invites`，由畫面列出這個帳號收到的邀請。
///
/// 裝了 App 的手機點連結時，系統會把整個 https 網址交給 App。在入口就換好，
/// 後面的分取、去重和打開畫面都只有一種寫法。iPhone 在原生層用相同的規則先換，
/// 見 `DeepLinkQueue.accepted`。
///
/// 網址是別人給的，每一項都要完全相同才換：Android 的其他 App 可以指名把任何網址
/// 交給我們，不會經過網域驗證。沒有換的仍然是 https，`DeepLinkService.isSupported` 不收。
Uri canonicalLink(Uri uri) {
  if (!uri.isScheme('https') ||
      uri.host != inviteHost ||
      uri.hasPort ||
      uri.userInfo.isNotEmpty ||
      uri.path != invitePath) {
    return uri;
  }
  final Map<String, List<String>> query;
  try {
    query = uri.queryParametersAll;
  } on FormatException {
    return uri; // 例如 %FF，解不出文字
  }
  return switch ((query['invite'], query['invited'])) {
    // 被信箱軟體切斷的也打開，由畫面說明不能用。內容不帶進來，只留一個一定不對的值。
    ([final token], _) when token.isNotEmpty => Uri(
      scheme: 'assetpilot',
      host: 'ledger',
      path: '/invite',
      queryParameters: {'token': isInviteToken(token) ? token : 'broken'},
    ),
    (null, ['1']) => Uri(
      scheme: 'assetpilot',
      host: 'ledger',
      path: '/invites',
    ),
    _ => uri,
  };
}
