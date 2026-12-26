import 'dart:async';
import 'dart:math';

import 'package:url_launcher/url_launcher.dart';

import 'api_client.dart';
import 'l10n.dart';
import 'platform/app_link_service.dart';

/// 32 bytes of CSPRNG randomness, hex-encoded.
String _generateDeviceNonce() {
  final random = Random.secure();
  final bytes = List<int>.generate(32, (_) => random.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

class PasskeyAuth {
  static const callbackScheme = 'assetpilot';
  static const callbackHost = 'auth-ticket';

  /// 取回冷啟動連結時，只看 Passkey 自己的回呼 host。
  ///
  /// 避免把 Widget／Siri 的記帳連結誤當成登入回呼。
  static const List<String> _callbackHosts = [callbackHost];

  /// 瀏覽器被關掉時 App 不會知道，由使用者按「取消」來完成 [cancelled]，
  /// 這時不再等下去，拋 [SignInCancelled]。
  ///
  /// 有 [renewal] 時是同一個人重新確認身分，換成別人會拋 [OtherAccount]。
  static Future<void> signIn({
    required String baseUrl,
    String? turnstileToken,
    Future<void>? cancelled,
    LoginRenewal? renewal,
  }) async {
    final appLinks = AppLinkService.instance;
    // 還沒開始等就取消時，錯誤留給下面的 await。
    final completer = Completer<Uri>()..future.ignore();
    var dropped = false;
    cancelled?.then((_) {
      dropped = true;
      if (!completer.isCompleted) {
        completer.completeError(const SignInCancelled());
      }
    });
    void completeIfCallback(Uri uri) {
      if (uri.scheme == callbackScheme &&
          uri.host == callbackHost &&
          uri.queryParameters['ticket'] != null &&
          !completer.isCompleted) {
        completer.complete(uri);
      }
    }

    // 綁定本次 handoff：deviceNonce 只透過這個 outbound URL 交給網頁端，從不出現
    // 在 assetpilot://auth-ticket 回呼裡，因此攔截到回呼 URI 的第三方無法取得，
    // 兌換時仍需由本 App 從記憶體中原樣附上才能通過驗證（見安全報告 AUTHZ-VULN-07）。
    final deviceNonce = _generateDeviceNonce();

    // Android 的 initial link 在 App 執行期間一直都在：App 如果是被上一次的票券
    // 喚起的，每次都會讀到那一張。開瀏覽器以前就有的都不是這一次的。
    final stale = <String>{};
    Future<Uri?> next() => appLinks.takeInitialLink(hosts: _callbackHosts);
    for (var uri = await next(); uri != null; uri = await next()) {
      if (!stale.add('$uri')) break;
    }

    final sub = appLinks.links.listen(completeIfCallback);
    final Uri cb;
    try {
      if (completer.isCompleted) await completer.future;
      final passkeyUri = Uri.parse('$baseUrl/app/passkey-login');
      final launched = await launchUrl(
        passkeyUri.replace(
          queryParameters: {
            ...passkeyUri.queryParameters,
            'deviceNonce': deviceNonce,
            if (turnstileToken != null && turnstileToken.isNotEmpty)
              'turnstileToken': turnstileToken,
          },
        ),
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw ApiException(
          0,
          trKey('mobileLegacyUnableToOpenTheBrowserForPasskeySign'),
        );
      }

      // 冷啟動回呼：App 被 assetpilot://auth-ticket 喚起時，連結只會出現一次。
      final initialUri = await next();
      if (initialUri != null && !stale.contains('$initialUri')) {
        completeIfCallback(initialUri);
      }

      try {
        cb = await completer.future.timeout(Duration(minutes: 5));
      } on TimeoutException {
        throw ApiException(
          0,
          trKey('mobileLegacyPasskeySignInTimedOutOrWasCancelled'),
        );
      }
    } finally {
      await sub.cancel();
    }
    if (dropped) throw const SignInCancelled();
    await ApiClient.instance.exchangeAppAuthTicket(
      cb.queryParameters['ticket']!,
      deviceNonce: deviceNonce,
      abandoned: () => dropped,
      renewal: renewal,
    );
  }
}
