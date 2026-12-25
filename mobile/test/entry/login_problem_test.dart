// 登入失敗時要講對原因。例子和網頁的 tests/lib/loginProblem.test.ts 相同。
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/entry/login_problem.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  LoginProblem google(int status, String message) =>
      LoginProblem.from(ApiException(status, message), LoginTrouble.google);
  LoginProblem passkey(int status, String message) =>
      LoginProblem.from(ApiException(status, message), LoginTrouble.passkey);

  test('每一種都有原因和下一步', () {
    for (final trouble in LoginTrouble.values) {
      expect(trouble.title, isNot(startsWith('ui')), reason: trouble.name);
      expect(trouble.hint, isNot(startsWith('ui')), reason: trouble.name);
      expect(trouble.hint, endsWith('。'), reason: trouble.name);
    }
  });

  test('伺服器說的原因', () {
    for (final (status, message, trouble) in [
      (403, '此 Email 未被管理員允許註冊', LoginTrouble.emailNotAllowed),
      (403, '目前已關閉第三方服務註冊，請聯絡管理員開放第三方登入', LoginTrouble.registrationClosed),
      (403, '帳號已停用，請聯繫管理員', LoginTrouble.disabled),
      (
        403,
        '這個信箱的帳號已連結另一個 Google 帳號，請用原本的 Google 帳號或 Passkey 登入，再到「帳號設定」更換。',
        LoginTrouble.otherGoogle,
      ),
      (400, 'state_mismatch', LoginTrouble.googleExpired),
      (403, '真人驗證服務暫時無法使用，請稍後再試', LoginTrouble.humanDown),
      (403, '請先完成真人驗證', LoginTrouble.human),
      (429, '登入嘗試次數過多，請 15 分鐘後再試', LoginTrouble.tooMany),
      (403, '裝置完整性驗證未通過，請於 Google Play 安裝的官方 App 重試', LoginTrouble.integrity),
    ]) {
      final problem = google(status, message);
      expect(problem.trouble, trouble, reason: message);
      expect(problem.title, trouble.title, reason: message);
    }
    expect(
      passkey(401, '找不到對應的 Passkey 憑證').trouble,
      LoginTrouble.passkeyUnknown,
    );
    expect(
      passkey(401, 'Passkey 驗證失敗：bad signature').trouble,
      LoginTrouble.passkeyRejected,
    );
    expect(passkey(401, 'App 登入憑證已過期或無效').trouble, LoginTrouble.passkeyExpired);
  });

  test('沒見過的中文說明照樣顯示，代碼不顯示', () {
    final busy = passkey(503, '資料庫連線暫時不可用，請稍後再試');
    expect(busy.trouble, LoginTrouble.server);
    expect(busy.title, '資料庫連線暫時不可用，請稍後再試');
    expect(google(400, 'some_new_code').title, LoginTrouble.google.title);
    final bare = google(502, '請求失敗（HTTP 502）');
    expect(bare.trouble, LoginTrouble.server);
    expect(bare.title, LoginTrouble.server.title);
  });

  test('App 自己遇到的：連不上、等太久、瀏覽器沒打開', () {
    expect(
      google(0, '無法連線到後端（https://wrong.example）：SocketException').trouble,
      LoginTrouble.network,
    );
    expect(
      google(
        0,
        trKey('mobileLegacyGoogleSignInTimedOutOrWasCancelled'),
      ).trouble,
      LoginTrouble.googleUnfinished,
    );
    expect(
      google(0, trKey('mobileLegacyGoogleSignInStateMismatchTryAgain')).trouble,
      LoginTrouble.googleExpired,
    );
    expect(
      passkey(
        0,
        trKey('mobileLegacyPasskeySignInTimedOutOrWasCancelled'),
      ).trouble,
      LoginTrouble.passkeyUnfinished,
    );
    expect(
      passkey(
        0,
        trKey('mobileLegacyUnableToOpenTheBrowserForPasskeySign'),
      ).trouble,
      LoginTrouble.browser,
    );
    expect(
      LoginProblem.from(
        PlatformException(code: 'ACTIVITY_NOT_FOUND'),
        LoginTrouble.passkey,
      ).trouble,
      LoginTrouble.browser,
    );
    // 程式的例外名稱不能給人看。
    final odd = LoginProblem.from(
      const FormatException('Unexpected character'),
      LoginTrouble.google,
    );
    expect(odd.title, LoginTrouble.google.title);
  });

  test('回應成功卻沒有登入資料，不算登入成功也不怪使用者', () {
    final problem = google(
      200,
      trKey('mobileLegacyTheGoogleSignInResponseDidNotInclude'),
    );
    expect(problem.trouble, LoginTrouble.server);
    expect(problem.title, LoginTrouble.server.title);
  });

  test('比對的文字和網頁相同，而且還在伺服器的程式裡', () {
    final web = File('../lib/loginProblem.ts');
    final server = Directory('../server/internal');
    if (!web.existsSync() || !server.existsSync()) {
      markTestSkipped('只有 mobile 資料夾，沒有網頁與伺服器的程式');
      return;
    }
    final table = RegExp(
      r"^  \['(.+)', '(\w+)'\],$",
      multiLine: true,
    ).allMatches(web.readAsStringSync()).map((m) => (m[1]!, m[2]!)).toList();
    expect(table, isNotEmpty);
    expect(
      [for (final (text, trouble) in loginServerTexts) (text, trouble.name)]
          .take(table.length),
      table,
    );
    final source = [
      for (final name in ['auth', 'login', 'oauthlogin', 'httpapi', 'appauth'])
        for (final file in Directory('${server.path}/$name').listSync())
          if (file is File &&
              file.path.endsWith('.go') &&
              !file.path.endsWith('_test.go'))
            file.readAsStringSync(),
    ].join('\n');
    for (final (text, _) in loginServerTexts) {
      expect(source, contains(text));
    }
  });
}
