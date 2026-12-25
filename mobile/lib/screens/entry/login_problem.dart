import 'package:flutter/services.dart' show PlatformException;

import '../../api_client.dart';
import '../../l10n.dart';

/// 登入失敗時要說什麼：原因和下一步。和網頁的 `lib/loginProblem.ts` 同一套說法，
/// 只有 App 才會遇到的（瀏覽器沒打開、等太久）另外寫。
enum LoginTrouble {
  network,
  server,
  tooMany,
  disabled,
  setupUnfinished,
  originSetup,
  human,
  humanDown,
  browser,
  integrity,
  googleUnfinished,
  googleExpired,
  googleRejected,
  googleSetup,
  googleUnverified,
  otherGoogle,
  emailNotAllowed,
  registrationClosed,
  google,
  passkeyUnfinished,
  passkeyExpired,
  passkeyUnknown,
  passkeyRejected,
  passkey,
  apple;

  String get title => trKey(switch (this) {
    network => 'uiEntryProblemNetworkTitle',
    server => 'uiEntryProblemServerTitle',
    tooMany => 'uiEntryProblemTooManyTitle',
    disabled => 'uiEntryProblemDisabledTitle',
    setupUnfinished => 'uiEntryProblemSetupUnfinishedTitle',
    originSetup => 'uiAppEntryProblemOriginSetupTitle',
    human => 'uiEntryProblemHumanTitle',
    humanDown => 'uiEntryProblemHumanDownTitle',
    browser => 'uiAppEntryProblemBrowserTitle',
    integrity => 'uiAppEntryProblemIntegrityTitle',
    googleUnfinished => 'uiAppEntryProblemGoogleUnfinishedTitle',
    googleExpired => 'uiEntryProblemGoogleExpiredTitle',
    googleRejected => 'uiEntryProblemGoogleRejectedTitle',
    googleSetup => 'uiEntryProblemGoogleSetupTitle',
    googleUnverified => 'uiEntryProblemGoogleUnverifiedTitle',
    otherGoogle => 'uiEntryProblemOtherGoogleTitle',
    emailNotAllowed => 'uiEntryProblemEmailNotAllowedTitle',
    registrationClosed => 'uiEntryProblemRegistrationClosedTitle',
    google => 'uiEntryProblemGoogleTitle',
    passkeyUnfinished => 'uiEntryProblemPasskeyCancelledTitle',
    passkeyExpired => 'uiEntryProblemPasskeyExpiredTitle',
    passkeyUnknown => 'uiEntryProblemPasskeyUnknownTitle',
    passkeyRejected => 'uiEntryProblemPasskeyRejectedTitle',
    passkey => 'uiEntryProblemPasskeyTitle',
    apple => 'uiAppEntryProblemAppleTitle',
  });

  String get hint => trKey(switch (this) {
    network => 'uiEntryProblemNetworkHint',
    server => 'uiEntryProblemServerHint',
    tooMany => 'uiEntryProblemTooManyHint',
    disabled => 'uiEntryProblemDisabledHint',
    setupUnfinished => 'uiEntryProblemSetupUnfinishedHint',
    originSetup => 'uiAppEntryProblemOriginSetupHint',
    human => 'uiEntryProblemHumanHint',
    humanDown => 'uiAppEntryProblemHumanDownHint',
    browser => 'uiAppEntryProblemBrowserHint',
    integrity => 'uiAppEntryProblemIntegrityHint',
    googleUnfinished => 'uiAppEntryProblemGoogleUnfinishedHint',
    googleExpired => 'uiEntryProblemGoogleExpiredHint',
    googleRejected => 'uiEntryProblemGoogleRejectedHint',
    googleSetup => 'uiEntryProblemGoogleSetupHint',
    googleUnverified => 'uiEntryProblemGoogleUnverifiedHint',
    otherGoogle => 'uiEntryProblemOtherGoogleHint',
    emailNotAllowed => 'uiEntryProblemEmailNotAllowedHint',
    registrationClosed => 'uiEntryProblemRegistrationClosedHint',
    google => 'uiEntryProblemGoogleHint',
    passkeyUnfinished => 'uiAppEntryProblemPasskeyUnfinishedHint',
    passkeyExpired => 'uiEntryProblemPasskeyExpiredHint',
    passkeyUnknown => 'uiEntryProblemPasskeyUnknownHint',
    passkeyRejected => 'uiEntryProblemPasskeyRejectedHint',
    passkey => 'uiEntryProblemPasskeyHint',
    apple => 'uiAppEntryProblemAppleHint',
  });
}

/// 伺服器的登入錯誤沒有代碼，只能看文字，順序有意義。
///
/// 前面幾項和網頁的 `SERVER_TEXTS` 相同，測試會確認兩邊一致，而且這些文字
/// 還在 `server/internal` 裡。最後兩項只有 App 會收到。
const loginServerTexts = [
  ('此 Email 未被管理員允許註冊', LoginTrouble.emailNotAllowed),
  ('目前已關閉第三方服務註冊', LoginTrouble.registrationClosed),
  ('系統初始化尚未完成', LoginTrouble.setupUnfinished),
  ('帳號已停用', LoginTrouble.disabled),
  ('已連結另一個 Google 帳號', LoginTrouble.otherGoogle),
  ('Email 還沒有驗證', LoginTrouble.googleUnverified),
  ('state_mismatch', LoginTrouble.googleExpired),
  ('invalid_code', LoginTrouble.googleExpired),
  ('invalid_redirect_uri', LoginTrouble.googleSetup),
  ('Google SSO', LoginTrouble.googleSetup),
  ('Google 授權碼交換失敗', LoginTrouble.googleRejected),
  ('無法取得 Google 帳號 Email', LoginTrouble.googleRejected),
  ('Google 登入失敗', LoginTrouble.googleRejected),
  ('真人驗證服務暫時無法使用', LoginTrouble.humanDown),
  ('Turnstile 尚未設定完成', LoginTrouble.humanDown),
  ('真人驗證', LoginTrouble.human),
  ('Challenge 已過期或無效', LoginTrouble.passkeyExpired),
  ('找不到對應的 Passkey 憑證', LoginTrouble.passkeyUnknown),
  ('使用者不存在', LoginTrouble.passkeyUnknown),
  ('Passkey 驗證失敗', LoginTrouble.passkeyRejected),
  ('伺服器未設定允許的網域', LoginTrouble.originSetup),
  ('不被信任的請求來源', LoginTrouble.originSetup),
  ('App 登入憑證已過期或無效', LoginTrouble.passkeyExpired),
  ('裝置完整性驗證未通過', LoginTrouble.integrity),
];

class LoginProblem {
  const LoginProblem(this.trouble, {this.said});

  final LoginTrouble trouble;

  /// 伺服器說得出原因，但這裡沒有準備對應的說明時，用它的說法當標題。
  final String? said;

  String get title => said ?? trouble.title;
  String get hint => trouble.hint;

  /// [fallback] 是看不出原因時的說法，依用哪一種方式登入而不同。
  factory LoginProblem.from(Object error, LoginTrouble fallback) {
    // 手機沒有瀏覽器，或瀏覽器拒絕打開。
    if (error is PlatformException) {
      return LoginProblem(
        fallback == LoginTrouble.apple ? fallback : LoginTrouble.browser,
      );
    }
    if (error is! ApiException) return LoginProblem(fallback);
    final ApiException(:statusCode, :message) = error;
    // 狀態碼 0 是 App 自己寫的，沒有送到伺服器或沒有收到回應。
    if (statusCode == 0) return LoginProblem(_local(message, fallback));
    if (statusCode == 429) return const LoginProblem(LoginTrouble.tooMany);
    for (final (text, trouble) in loginServerTexts) {
      if (message.contains(text)) return LoginProblem(trouble);
    }
    // 回應成功卻沒有登入資料，是伺服器或中間的網路有問題。
    final trouble = statusCode >= 500 || statusCode < 300
        ? LoginTrouble.server
        : fallback;
    // 沒見過的說明照樣顯示；英文代碼與狀態碼就不顯示。
    final readable =
        statusCode >= 300 &&
        message.runes.any((c) => c > 0x7f) &&
        !message.contains('HTTP');
    return LoginProblem(trouble, said: readable ? message : null);
  }

  static LoginTrouble _local(String message, LoginTrouble fallback) {
    if (message.startsWith('無法連線到後端')) return LoginTrouble.network;
    return {
          trKey('mobileLegacyGoogleSignInTimedOutOrWasCancelled'):
              LoginTrouble.googleUnfinished,
          trKey('mobileLegacyPasskeySignInTimedOutOrWasCancelled'):
              LoginTrouble.passkeyUnfinished,
          trKey('mobileLegacyGoogleSignInStateMismatchTryAgain'):
              LoginTrouble.googleExpired,
          trKey('mobileLegacyUnableToOpenTheBrowserForGoogleSign'):
              LoginTrouble.browser,
          trKey('mobileLegacyUnableToOpenTheBrowserForPasskeySign'):
              LoginTrouble.browser,
        }[message] ??
        fallback;
  }
}
