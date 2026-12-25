import 'dart:async';

import 'package:url_launcher/url_launcher.dart';

import 'api_client.dart';
import 'l10n.dart';
import 'platform/app_link_service.dart';

/// Google SSO（Authorization Code Flow，系統瀏覽器 + App Link 回呼）。
///
/// 流程：
/// 1. 跟後端取一次性 state。
/// 2. 用系統瀏覽器開 Google 授權頁（redirect_uri 指向後端的 App Link 路徑）。
/// 3. 使用者登入後 Google 導回 `<baseUrl>/app/google-callback?code=…&state=…`，
///    由 Android App Link 喚起本 App，[AppLinks] 收到該 URI。
/// 4. 核對 state、取出 code，POST 給後端以 client_secret 兌換並登入。
class GoogleAuth {
  static const callbackPath = '/app/google-callback';
  static const callbackScheme = 'assetpilot';
  static const callbackHost = 'google-callback';

  /// 取回冷啟動／最近連結時，只看 Google 自己的回呼 host。
  ///
  /// 避免把 Widget／Siri 的記帳連結誤當成登入回呼。
  static const List<String> _callbackHosts = [callbackHost];

  /// 執行 Google 登入；成功則 [ApiClient] 已持有 Cookie。失敗拋 [ApiException]。
  ///
  /// 瀏覽器被關掉時 App 不會知道，由使用者按「取消」來完成 [cancelled]，
  /// 這時不再等下去，拋 [SignInCancelled]。
  static Future<void> signIn({
    required String clientId,
    required String baseUrl,
    String? turnstileToken,
    Future<void>? cancelled,
  }) async {
    final redirectUri = '$baseUrl$callbackPath';
    final stateData = await ApiClient.instance.googleState();
    final state = stateData['state'] ?? '';
    final bindingToken = stateData['bindingToken'] ?? '';

    if (state.isEmpty || bindingToken.isEmpty) {
      throw ApiException(
        0,
        trKey('mobileLegacyGoogleSignInStateMismatchTryAgain'),
      );
    }
    final redirect = Uri.parse(redirectUri);
    final authUrl = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'scope': 'openid email profile',
      'state': state,
      'prompt': 'select_account',
    });

    final appLinks = AppLinkService.instance;
    // 還沒開始等就取消時，錯誤留給下面的 await。
    final completer = Completer<Uri>()..future.ignore();
    var dropped = false;
    void completeIfCallback(Uri uri) {
      if (uri.userInfo.isNotEmpty) return; // 結尾的 # 不影響結果，有些轉址會多帶一個
      final isHttpsAppLink =
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.origin == redirect.origin &&
          uri.path == redirect.path;
      final isCustomScheme =
          uri.scheme == callbackScheme &&
          uri.host == callbackHost &&
          !uri.hasPort &&
          (uri.path.isEmpty || uri.path == '/');
      if (!isHttpsAppLink && !isCustomScheme) return;
      // 只接受一個回覆。其他 App Link 不應結束正在等待的登入。
      final params = uri.queryParametersAll;
      if (params['state']?.length != 1 ||
          params.containsKey('code') == params.containsKey('error')) {
        return;
      }
      final answer = params['code'] ?? params['error'];
      if (answer != null &&
          answer.length == 1 &&
          answer.single.isNotEmpty &&
          !completer.isCompleted) {
        completer.complete(uri);
      }
    }

    cancelled?.then((_) {
      dropped = true;
      if (!completer.isCompleted) {
        completer.completeError(const SignInCancelled());
      }
    });

    // 啟動瀏覽器前先記錄目前的 initial link。initial link 會回傳「最初喚起 App
    // 的 URI」且具持久性：上一次 Google 登入的回呼會殘留於此。若直接拿來比對，
    // 第二次登入會立刻被舊回呼（帶舊 state）完成，導致「登入狀態不符」。
    final staleInitialUri = await appLinks.peekInitialLink(
      hosts: _callbackHosts,
    );

    final sub = appLinks.links.listen(completeIfCallback);

    final Uri cb;
    try {
      if (completer.isCompleted) await completer.future;
      // 用 in-app 瀏覽器分頁（Android Custom Tab）開授權頁，登入完成後可由
      // closeInAppWebView() 主動關閉；外部瀏覽器（externalApplication）無法被關閉，
      // 會在導回 App 後殘留。
      final launched = await launchUrl(
        authUrl,
        mode: LaunchMode.inAppBrowserView,
      );
      if (!launched) {
        throw ApiException(
          0,
          trKey('mobileLegacyUnableToOpenTheBrowserForGoogleSign'),
        );
      }

      // 僅在 initial link 與啟動前不同（真正的冷啟動回呼）時才採用，
      // 避免把上一次登入殘留的舊回呼當成本次結果。
      final initialUri = await appLinks.peekInitialLink(hosts: _callbackHosts);
      if (initialUri != null &&
          initialUri.toString() != staleInitialUri?.toString()) {
        completeIfCallback(initialUri);
      }

      try {
        cb = await completer.future.timeout(Duration(minutes: 5));
      } on TimeoutException {
        throw ApiException(
          0,
          trKey('mobileLegacyGoogleSignInTimedOutOrWasCancelled'),
        );
      }
    } finally {
      await sub.cancel();
      // 收到回呼導回 App 後，關閉殘留的 in-app 瀏覽器分頁（未開啟時為 no-op）。
      // 要在換登入資料以前關：那一步可能很久，取消後改用別的方式登入時，
      // 才不會關掉後來打開的那一個。
      await closeInAppWebView();
    }

    final returnedState = cb.queryParameters['state'] ?? '';
    if (returnedState != state) {
      throw ApiException(
        0,
        trKey('mobileLegacyGoogleSignInStateMismatchTryAgain'),
      );
    }
    final code = cb.queryParameters['code'];
    if (code == null) {
      throw ApiException(
        0,
        trKey('mobileLegacyGoogleSignInTimedOutOrWasCancelled'),
      );
    }
    if (dropped) throw const SignInCancelled();
    await ApiClient.instance.googleLogin(
      code: code,
      redirectUri: redirectUri,
      state: state,
      bindingToken: bindingToken,
      turnstileToken: turnstileToken,
      abandoned: () => dropped,
    );
  }
}
