import '../api_client.dart';

/// 確認身分、復原碼與綁定 Google 用的端點。
extension LoginApi on ApiClient {
  /// 做危險的事之前要怎麼確認身分：`none`、`passkey` 或 `login`。比較舊的伺服器沒有說時是空字串。
  Future<String> neededProof() async =>
      '${(await getMap('/api/account/passkey/challenge'))['reauth'] ?? ''}';

  /// 換一批復原碼，舊的馬上失效。內容只有這一次拿得到。
  Future<List<String>> makeRecoveryCodes() async {
    final reply = await request(
      'POST',
      '/api/account/recovery-codes',
      body: const <String, Object>{},
    );
    final codes = reply is Map ? reply['codes'] : null;
    // 看不懂的回應代表不知道有沒有換掉，不能說失敗。
    if (codes is! List || codes.isEmpty) throw const FormatException('codes');
    return [for (final code in codes) '$code'];
  }

  /// 綁定用的 state，只有同一個登入能用。
  Future<({String state, String proof})> googleLinkState() async {
    final reply = await getMap('/api/auth/google/state?purpose=link');
    return (
      state: '${reply['state'] ?? ''}',
      proof: '${reply['reauth'] ?? ''}',
    );
  }

  Future<void> linkGoogle({
    required String code,
    required String redirectUri,
    required String state,
  }) => request(
    'POST',
    '/api/account/link-google',
    body: {'code': code, 'redirect_uri': redirectUri, 'state': state},
  );
}
