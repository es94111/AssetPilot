part of '../api_client.dart';

/// 重新確認身分時要換掉的登入：一定要是同一個人，而且等待的時候沒有登出或換人。
class LoginRenewal {
  const LoginRenewal._(this.userId, this._cookie);

  final String userId;
  final String _cookie;
}

/// 瀏覽器裡登入的是另一個帳號。App 還是原本的登入。
class OtherAccount implements Exception {
  const OtherAccount();
}

/// 「先確認是本人」：伺服器看的是這個登入多久以前登入的，所以重新登入一次、換成新的登入。
///
/// 不登出，也不動帳本、草稿和這台手機的設定。舊的登入換好以後才撤銷。
extension LoginRenewing on ApiClient {
  /// [userId] 是現在登入的人。沒有登入時是 null。
  LoginRenewal? renewal(String userId) => switch (_cookie) {
    final cookie? => LoginRenewal._(userId, cookie),
    null => null,
  };

  Future<void> _renew(
    http.Response res,
    LoginRenewal old, {
    required String missing,
    bool Function()? abandoned,
  }) async {
    final given = ApiClient._cookieOf(res);
    if (given == null) throw ApiException(200, missing);
    Object? who;
    try {
      who =
          ((jsonDecode(utf8.decode(res.bodyBytes)) as Map)['user']
              as Map)['id'];
    } catch (_) {
      // 看不出是誰，當成不是同一個人。
    }
    final dropped = old._cookie != _cookie || (abandoned?.call() ?? false);
    if (dropped || who != old.userId) {
      // 沒有用到的登入不能留在伺服器上。
      unawaited(_revoke(given));
      throw dropped ? const SignInCancelled() : const OtherAccount();
    }
    _cookie = given;
    try {
      await _persistCookie();
    } catch (_) {
      // 這次能用，但手機上存的還是舊的。舊的要留著，下次打開 App 才不會被登出。
      return;
    }
    unawaited(_retire(old));
  }

  /// 撤銷舊的登入，再把跟著它的東西登記到新的登入：手機通知，和 iPhone 的付款通知擷取。
  Future<void> _retire(LoginRenewal old) async {
    await _revoke(old._cookie);
    final now = _cookie;
    bool same() => now != null && now == _cookie;
    if (!same()) return;
    await PushService.instance.sync(old.userId);
    final capture = NotificationCapturePlatform.snapshot.value;
    if (capture.revision == null || capture.ownerId != old.userId) return;
    try {
      final settings = await notificationCaptureConfiguration();
      // 規定改過的話，要本人重新同意，不能替他打開。
      if (settings['revision'] != capture.revision || !same()) return;
      final grant = await authorizeNotificationCapture(capture.revision!);
      if (!same()) return;
      await NotificationCapturePlatform.enable(
        ownerId: old.userId,
        baseURL: baseUrl,
        token: grant['token'] as String,
        revision: grant['revision'] as String,
        sources: settings['sources'] as List,
      );
    } catch (_) {
      // 沒有接上時，那一頁會說要重新打開。
    }
  }
}
