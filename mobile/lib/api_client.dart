import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, SocketException;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_widget_sync.dart';
import 'play_integrity.dart';
import 'platform/platform_info.dart';
import 'platform/deep_link_service.dart';
import 'platform/notification_capture.dart';
import 'platform/secure_store.dart';
import 'platform/widget_snapshot_service.dart';
import 'offline/offline_draft_store.dart';
import 'l10n.dart';

/// API 呼叫失敗時拋出，保留伺服器提供的錯誤訊息。
class ApiException implements Exception {
  final int statusCode;
  final String message;
  ApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

/// 與 AssetPilot Next.js 後端溝通的單例 client。
///
/// 後端認證採 httpOnly Cookie（JWT `authToken`）。Dart 的 [http] 套件不會自動
/// 管理 Cookie，因此這裡手動從登入回應擷取 `Set-Cookie`，並在後續請求帶回
/// `Cookie` 標頭。為避免登入憑證以明文落地，Cookie 改存於 Android Keystore
/// 加密的 [FlutterSecureStorage]（Android Keystore-backed storage）。
class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  static const _kCookie = 'authCookie';
  static const _kAppDeviceId = 'appDeviceId';

  /// 目前選取的帳本（issue #281）。未設定時代表個人帳本，行為與過往版本相同。
  static const _kActiveLedger = 'activeLedgerId';

  /// 後端以 `x-ledger-id` 決定記帳資料的帳本範圍；與 Web 端 lib/clientApi.ts 同名。
  static const ledgerHeader = 'x-ledger-id';

  /// 需要帶上帳本範圍的 API 前綴。需與 lib/ledgerPolicy.ts 的
  /// LEDGER_DATA_API_PREFIXES 一致（含 #283 已納入帳本的投資與匯率資料）。
  static const _ledgerDataPrefixes = <String>[
    '/api/accounts',
    '/api/calendar',
    '/api/categories',
    '/api/credit-card-repayment-summaries',
    '/api/dashboard',
    '/api/budgets',
    '/api/recurring',
    '/api/reports',
    '/api/transactions',
    '/api/imports/progress',
    '/api/stocks',
    '/api/stock-transactions',
    '/api/stock-dividends',
    '/api/stock-recurring',
    '/api/stock-realized',
    '/api/stock-realized-pl',
    '/api/stock-settings',
    '/api/exchange-rates',
    // 010-bank-broker-reconciliation（issue #251）：對帳匯入讀寫帳本交易，
    // 需與 lib/ledgerPolicy.ts 的 LEDGER_DATA_API_PREFIXES 一致。
    '/api/reconciliation',
    '/api/invoices',
  ];

  /// 目前選取的帳本 id；空字串代表個人帳本。
  String _activeLedgerId = '';

  /// 目前帳本是否唯讀（viewer）。由 [ledgers]／[refreshLedgerRole] 更新；
  /// 只影響 UI 的寫入入口與本地提前拒絕，伺服器端仍會逐次驗證角色。
  final _activeLedgerReadOnly = ValueNotifier<bool>(false);

  String get activeLedgerId => _activeLedgerId;

  bool get activeLedgerReadOnly => _activeLedgerReadOnly.value;

  ValueListenable<bool> get activeLedgerReadOnlyChanges =>
      _activeLedgerReadOnly;

  bool isPersonalLedgerFor(String userId) =>
      _activeLedgerId.isEmpty || _activeLedgerId == 'personal:$userId';

  /// 該路徑是否屬於記帳資料（需套用帳本範圍）。
  static bool isLedgerDataPath(String path) {
    final clean = path.split('?').first;
    return _ledgerDataPrefixes.any(
      (prefix) => clean == prefix || clean.startsWith('$prefix/'),
    );
  }

  /// 固定正式後台；App 不提供使用者自行修改，避免 OAuth/CSRF 設定不一致。
  static const defaultBaseUrl = 'https://asset.shao.one';

  String _baseUrl = defaultBaseUrl;
  String? _cookie; // 例："authToken=xxxxx"
  String? _appDeviceId;
  final ValueNotifier<bool> authState = ValueNotifier(false);

  @visibleForTesting
  static http.Client Function()? testClientFactory;

  String get baseUrl => _baseUrl;
  bool get isLoggedIn => _cookie != null;

  /// 顯示受認證保護的媒體（如交易照片）時，提供給 `Image.network` 的標頭。
  /// `/file` 端點走與一般 GET 相同的 Cookie 認證。
  Map<String, String> mediaHeaders() => _headers(path: '/api/transactions');

  /// 交易附件原圖的完整 URL，供 `Image.network` 搭配 [mediaHeaders] 載入。
  String attachmentFileUrl(String txId, String attachmentId) =>
      '$_baseUrl/api/transactions/$txId/attachments/$attachmentId/file';

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    _baseUrl = defaultBaseUrl;
    await p.remove('baseUrl');
    try {
      _cookie = await SecureStore.read(_kCookie);
      _appDeviceId = await SecureStore.read(_kAppDeviceId);
    } catch (_) {
      // 解密失敗（如裝置遷移後 Keystore 金鑰不可用）→ 清掉避免反覆失敗，使用者重新登入即可。
      _cookie = null;
      _appDeviceId = null;
      try {
        await SecureStore.delete(_kCookie);
        await SecureStore.delete(_kAppDeviceId);
      } catch (_) {}
    }
    if (_appDeviceId == null || _appDeviceId!.isEmpty) {
      _appDeviceId = _newAppDeviceId();
      try {
        await SecureStore.write(_kAppDeviceId, _appDeviceId!);
      } catch (_) {}
    }
    // 一次性遷移：把舊版明文存於 SharedPreferences 的 cookie 搬進加密儲存，並清除明文殘留。
    final legacy = p.getString(_kCookie);
    if (legacy != null && legacy.isNotEmpty) {
      _cookie ??= legacy;
      if (_cookie != null) {
        try {
          await SecureStore.write(_kCookie, _cookie!);
        } catch (_) {}
      }
      await p.remove(_kCookie);
    }
    _activeLedgerId = p.getString(_kActiveLedger) ?? '';
    if (_cookie == null) await NotificationCapturePlatform.endSession();
    authState.value = isLoggedIn;
  }

  /// 切換帳本並持久化；呼叫端切換後必須重新載入畫面資料（見 LedgerScreen）。
  Future<void> setActiveLedgerId(
    String ledgerId, {
    bool readOnly = false,
  }) async {
    final changed = _activeLedgerId != ledgerId;
    _activeLedgerId = ledgerId;
    _activeLedgerReadOnly.value = readOnly;
    final p = await SharedPreferences.getInstance();
    if (ledgerId.isEmpty) {
      await p.remove(_kActiveLedger);
    } else {
      await p.setString(_kActiveLedger, ledgerId);
    }
    if (changed) {
      // 切換帳本時清除 iOS Widget 快照：快照只反映個人帳本，切到共享帳本
      // 後不能繼續顯示另一個帳本的收支金額（計畫書 5.3）。
      await WidgetSnapshotService.clear();
    }
  }

  /// 登出時回到個人帳本，避免下一位使用者沿用前一位的共享帳本選取。
  Future<void> clearActiveLedger() async {
    _activeLedgerId = '';
    _activeLedgerReadOnly.value = false;
    final p = await SharedPreferences.getInstance();
    await p.remove(_kActiveLedger);
  }

  // ── 低階請求 ────────────────────────────────────────────────

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  static String _newAppDeviceId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// 供 Sentry Logs 使用的「安全路徑」：去掉 query string，避免把使用者搜尋
  /// 關鍵字（`?keyword=…`）等可能機敏的查詢參數送進監控服務。路徑中的資源
  /// ID 為不可逆的隨機字串、非個資，保留以利定位是哪個端點出錯。
  String _logPath(String path) {
    final q = path.indexOf('?');
    return q == -1 ? path : path.substring(0, q);
  }

  /// 把後端回傳的統計欄位轉成筆數（同時容忍「數字」或「陣列」兩種形態），
  /// 供 Sentry Logs 記錄同步結果用；只取數量、不含任何明細內容。
  int _asCount(dynamic v) => v is num ? v.toInt() : (v is List ? v.length : 0);

  // 自訂 User-Agent，讓後端登入稽核能識別這是 AssetPilot App 及其平台。
  static final String _userAgent = () {
    return 'AssetPilotApp (${PlatformInfo.userAgentPlatform})';
  }();

  void _ensureLedgerWritable(String path) {
    if (activeLedgerReadOnly && isLedgerDataPath(path)) {
      throw ApiException(403, trKey('ledgerReadOnlyNotice'));
    }
  }

  Map<String, String> _headers({bool json = false, String path = ''}) => {
    if (json) 'Content-Type': 'application/json',
    // 只有記帳資料端點帶帳本範圍；未選取帳本（個人帳本）時完全不帶標頭。
    if (_activeLedgerId.isNotEmpty && isLedgerDataPath(path))
      ledgerHeader: _activeLedgerId,
    // 後端對帶 cookie 的寫入請求做 CSRF 來源檢查（middleware）。原生 App 不會
    // 自動帶 Origin，缺少時 isOriginAllowed('') 會回 false → 403。送出與後端
    // 同源的 Origin 讓寫入操作通過 CSRF 防護。
    'Origin': _baseUrl,
    'User-Agent': _userAgent,
    if (_appDeviceId != null && _appDeviceId!.isNotEmpty)
      'X-AssetPilot-Device-Id': _appDeviceId!,
    'Cookie': ?_cookie,
  };

  void _captureCookie(http.Response res) {
    final raw = res.headers['set-cookie'];
    if (raw == null) return;
    final m = RegExp(r'authToken=([^;,\s]+)').firstMatch(raw);
    if (m != null) _cookie = 'authToken=${m.group(1)}';
  }

  Future<void> _persistCookie() async {
    if (_cookie == null) {
      await SecureStore.delete(_kCookie);
    } else {
      await SecureStore.write(_kCookie, _cookie!);
    }
  }

  Future<void> _clearAuth() async {
    _cookie = null;
    await NotificationCapturePlatform.endSession();
    await _persistCookie();
    authState.value = false;
    await clearActiveLedger();
    await AppWidgetSync.clearDashboard();
    // 清除 iOS Widget 快照，避免登出後桌面仍顯示上一個帳號的收支金額。
    await WidgetSnapshotService.clear();
    // 清除尚未被主畫面接走的捷徑輸入（計畫書 5.2 步驟 7）。
    // 未清除的話，上一個帳號收到的 `assetpilot://transaction/new`
    // 會在下一個帳號登入後被取出，等於把別人的輸入帶進新帳號。
    await DeepLinkService.instance.clearPending();
    await OfflineDraftStore.clearRememberedUserId();
  }

  Future<void> _persistLogin() async {
    await NotificationCapturePlatform.endSession();
    await _persistCookie();
    authState.value = isLoggedIn;
  }

  /// 統一發送請求，回傳已解碼的 JSON（Map 或 List）。
  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Duration? timeout,
  }) async {
    // viewer 帳本一律不得寫入：在送出前就以伺服器相同的訊息拒絕，
    // 避免無謂的往返，也讓所有畫面共用同一道防線（伺服器仍是權威）。
    if (method != 'GET') _ensureLedgerWritable(path);
    final hasBody = body != null;
    final t = timeout ?? _timeout;
    late http.Response res;
    // GET 為冪等操作；後端偶發部署瞬斷／閘道逾時或行動網路切換時，重試一次
    // 通常就能成功。寫入請求不得自動重試，以免造成重複交易。
    Object? lastTransientGetError;
    int? retriedStatusCode;
    for (var attempt = 0; ; attempt++) {
      try {
        final uri = _uri(path);
        final headers = _headers(json: hasBody, path: path);
        final encoded = hasBody ? jsonEncode(body) : null;
        // 以 SentryHttpClient 包裝，讓每個 API 請求自動產生效能 span 與麵包屑
        // （方法／路徑／狀態碼／耗時），用於監控 API 延遲造成的效能下降。
        // 已處理的失敗不建立重複 error event；仍由下方結構化 log 保留安全的
        // path／狀態碼／例外型別。query string 由 sentry_config 的 hook 清除。
        final c = SentryHttpClient(
          client: testClientFactory?.call() ?? http.Client(),
        );
        try {
          switch (method) {
            case 'GET':
              res = await c.get(uri, headers: headers).timeout(t);
              break;
            case 'POST':
              res = await c
                  .post(uri, headers: headers, body: encoded)
                  .timeout(t);
              break;
            case 'PUT':
              res = await c
                  .put(uri, headers: headers, body: encoded)
                  .timeout(t);
              break;
            case 'DELETE':
              res = await c
                  .delete(uri, headers: headers, body: encoded)
                  .timeout(t);
              break;
            case 'PATCH':
              res = await c
                  .patch(uri, headers: headers, body: encoded)
                  .timeout(t);
              break;
            default:
              throw ArgumentError(
                trKey('mobileDynamicUnknownHttpMethod', {'method': method}),
              );
          }
        } finally {
          c.close();
        }
      } catch (e) {
        if (shouldRetryTransientGetException(method, path, e, attempt)) {
          lastTransientGetError = e;
          await Future.delayed(_retryDelay);
          continue;
        }
        // 已處理的連線層失敗（逾時、DNS、離線等）。只記端點與例外型別，
        // 不帶 body/個資；這是可由 UI 重試的 warning，不是未處理的 App error。
        Sentry.logger.warn(
          trKey('mobileLegacyApiRequestConnectionFailed'),
          attributes: {
            'http.method': SentryAttribute.string(method),
            'http.path': SentryAttribute.string(_logPath(path)),
            'error.type': SentryAttribute.string(e.runtimeType.toString()),
            'http.retry_count': SentryAttribute.int(
              lastTransientGetError == null ? 0 : 1,
            ),
            if (lastTransientGetError != null)
              'http.previous_error_type': SentryAttribute.string(
                lastTransientGetError.runtimeType.toString(),
              ),
          },
        );
        throw ApiException(0, '無法連線到後端（$_baseUrl）：$e');
      }

      // 500 可能是可重現的應用程式錯誤，不盲目重試；502/503/504/521 才視為
      // gateway/origin 暫時不可用。一次性 nonce/state 端點也不可自動重放。
      if (shouldRetryTransientGetStatus(
        method,
        path,
        res.statusCode,
        attempt,
      )) {
        retriedStatusCode = res.statusCode;
        await Future.delayed(_retryDelay);
        continue;
      }
      break;
    }

    if (res.statusCode == 401) {
      await _clearAuth();
      Sentry.logger.info(
        trKey('mobileLegacyApiReturned401TheExpiredLocalSessionWas'),
        attributes: {'http.path': SentryAttribute.string(_logPath(path))},
      );
      throw ApiException(
        401,
        trKey('mobileLegacyYourSessionExpiredSignInAgain'),
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      Sentry.logger.warn(
        trKey('mobileLegacyApiRequestFailed'),
        attributes: {
          'http.method': SentryAttribute.string(method),
          'http.path': SentryAttribute.string(_logPath(path)),
          'http.status_code': SentryAttribute.int(res.statusCode),
          'http.retry_count': SentryAttribute.int(
            retriedStatusCode == null ? 0 : 1,
          ),
          if (retriedStatusCode != null)
            'http.previous_status_code': SentryAttribute.int(retriedStatusCode),
        },
      );
      throw ApiException(res.statusCode, _errorMessage(res));
    }
    if (res.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  static const _timeout = Duration(seconds: 25);
  static const _retryDelay = Duration(seconds: 2);

  @visibleForTesting
  static bool shouldRetryTransientGetStatus(
    String method,
    String path,
    int statusCode,
    int attempt,
  ) =>
      method == 'GET' &&
      !_isSingleUseGetPath(path) &&
      attempt == 0 &&
      const {502, 503, 504, 521}.contains(statusCode);

  @visibleForTesting
  static bool shouldRetryTransientGetException(
    String method,
    String path,
    Object error,
    int attempt,
  ) =>
      method == 'GET' &&
      !_isSingleUseGetPath(path) &&
      attempt == 0 &&
      (error is http.ClientException ||
          error is TimeoutException ||
          error is SocketException);

  static bool _isSingleUseGetPath(String path) =>
      path.startsWith('/api/app/integrity/nonce') ||
      path.startsWith('/api/auth/google/state');

  String _errorMessage(http.Response res) {
    try {
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      // 有些回應的 error 是英文代碼，說明放在 message；有些相反。顯示有中文的那一個。
      final texts = body is Map
          ? [body['message'], body['error']].nonNulls.map((v) => '$v')
          : const <String>[];
      if (texts.isNotEmpty) {
        return texts.firstWhere(
          (text) => text.runes.any((c) => c > 0x7f),
          orElse: () => texts.last,
        );
      }
    } catch (_) {}
    return '請求失敗（HTTP ${res.statusCode}）';
  }

  Future<Map<String, dynamic>> _getMap(String path) async =>
      (await _send('GET', path) as Map).cast<String, dynamic>();

  Future<List<dynamic>> _getList(String path) async {
    final r = await _send('GET', path);
    if (r is List) return r;
    if (r is Map && r['data'] is List) return r['data'] as List;
    return [];
  }

  // ── 認證 ────────────────────────────────────────────────────

  /// 後端公開設定（是否開放註冊、是否啟用 Turnstile、site key…）。
  Future<Map<String, dynamic>> config() => _getMap('/api/config');

  String? _appleClientId;

  /// 後端設定的 Apple Service ID（`aud`）；後端未設定時回傳 null。
  ///
  /// 取得後會快取，避免每次綁定都重新請求 `/api/config`。
  Future<String?> appleClientId() async {
    if (_appleClientId != null) return _appleClientId;
    try {
      final cfg = await config();
      final id = cfg['appleClientId'];
      if (id is String && id.isNotEmpty) {
        _appleClientId = id;
        return id;
      }
    } catch (_) {
      // 設定取不到時交由呼叫端顯示錯誤。
    }
    return null;
  }

  /// 取得一次性 Play Integrity nonce（登入／註冊前向後端索取）。
  Future<String> integrityNonce() async {
    final m = await _getMap('/api/app/integrity/nonce');
    return '${m['nonce'] ?? ''}';
  }

  /// 取得 Play Integrity 欄位（nonce + token）併入第三方認證請求 body。
  /// 軟性：任何失敗都回空 Map，不阻斷登入。
  Future<Map<String, String>> _integrityFields() async {
    try {
      final nonce = await integrityNonce();
      if (nonce.isEmpty) return {};
      final token = await PlayIntegrity.requestToken(nonce);
      if (token == null) return {};
      return {'integrityNonce': nonce, 'integrityToken': token};
    } catch (_) {
      return {};
    }
  }

  /// 取得 Google OAuth 一次性 state（防 CSRF；後端會記住並於登入時核銷）。
  /// bindingToken 需在 [googleLogin] 原樣送回，證明兌換請求與取得 state 的
  /// 是同一個呼叫端，避免 OAuth 登入 CSRF（攻擊者用自己的 code+state 誘使
  /// 受害者的已登入畫面送出兌換請求）。
  Future<Map<String, String>> googleState() async {
    final m = await _getMap('/api/auth/google/state');
    final s = m['state'];
    if (s == null) throw ApiException(0, trKey('authErrorsGoogleStateFailed'));
    return {'state': '$s', 'bindingToken': '${m['bindingToken'] ?? ''}'};
  }

  /// 以授權碼換登入（後端用 client_secret 與 redirectUri 向 Google 兌換）。
  Future<void> googleLogin({
    required String code,
    required String redirectUri,
    required String state,
    required String bindingToken,
    String? turnstileToken,
  }) async {
    final integrity = await _integrityFields();
    late http.Response res;
    try {
      res = await http
          .post(
            _uri('/api/auth/google'),
            headers: _headers(json: true),
            body: jsonEncode({
              'code': code,
              'redirect_uri': redirectUri,
              'state': state,
              'bindingToken': bindingToken,
              'turnstileToken': ?turnstileToken,
              ...integrity,
            }),
          )
          .timeout(_timeout);
    } catch (e) {
      throw ApiException(0, '無法連線到後端（$_baseUrl）：$e');
    }
    if (res.statusCode == 200) {
      _captureCookie(res);
      if (_cookie == null) {
        throw ApiException(
          200,
          trKey('mobileLegacyTheGoogleSignInResponseDidNotInclude'),
        );
      }
      await _persistLogin();
      return;
    }
    throw ApiException(res.statusCode, _errorMessage(res));
  }

  /// 取得 Apple 登入所需的 state、bindingToken 與 nonce。
  ///
  /// - `state`：單次使用的流程識別。
  /// - `bindingToken`：綁定發起流程的 client，兌換 session 時必須原樣送回。
  /// - `nonce`：必須嵌入 Apple 身分令牌，後端驗證時比對，防止重放。
  ///
  /// [flow] 為 `link` 時，後端會要求已登入並把 state 綁定到該使用者，
  /// 用於把 Apple 身分綁到現有帳號。
  Future<Map<String, String>> appleState({String flow = 'login'}) async {
    final m = await _getMap('/api/auth/apple/state?flow=$flow');
    final s = m['state'];
    if (s == null) throw ApiException(0, trKey('authErrorsGoogleStateFailed'));
    return {
      'state': '$s',
      'bindingToken': '${m['bindingToken'] ?? ''}',
      'nonce': '${m['nonce'] ?? ''}',
    };
  }

  /// 把 Apple 身分綁定到目前已登入的帳號。
  Future<void> appleLink({
    required String identityToken,
    required String state,
    required String bindingToken,
  }) async {
    late http.Response res;
    try {
      res = await http
          .post(
            _uri('/api/account/link-apple'),
            headers: _headers(json: true),
            body: jsonEncode({
              'identityToken': identityToken,
              'state': state,
              'bindingToken': bindingToken,
            }),
          )
          .timeout(_timeout);
    } catch (e) {
      throw ApiException(0, '無法連線到後端（$_baseUrl）：$e');
    }
    if (res.statusCode == 200) return;
    throw ApiException(res.statusCode, _errorMessage(res));
  }

  /// 解除 Apple 登入綁定。
  Future<void> appleUnlink() async {
    late http.Response res;
    try {
      res = await http
          .post(
            _uri('/api/account/unlink-apple'),
            headers: _headers(json: true),
          )
          .timeout(_timeout);
    } catch (e) {
      throw ApiException(0, '無法連線到後端（$_baseUrl）：$e');
    }
    if (res.statusCode == 200) return;
    throw ApiException(res.statusCode, _errorMessage(res));
  }

  /// 以 Apple 身分令牌換取登入 session。
  Future<void> appleLogin({
    required String identityToken,
    required String state,
    required String bindingToken,
    String? fullName,
    String? turnstileToken,
  }) async {
    late http.Response res;
    try {
      res = await http
          .post(
            _uri('/api/auth/apple'),
            headers: _headers(json: true),
            body: jsonEncode({
              'identityToken': identityToken,
              'state': state,
              'bindingToken': bindingToken,
              if (fullName != null && fullName.isNotEmpty) 'fullName': fullName,
              'turnstileToken': ?turnstileToken,
            }),
          )
          .timeout(_timeout);
    } catch (e) {
      throw ApiException(0, '無法連線到後端（$_baseUrl）：$e');
    }
    if (res.statusCode == 200) {
      _captureCookie(res);
      if (_cookie == null) {
        throw ApiException(
          200,
          trKey('mobileLegacyTheGoogleSignInResponseDidNotInclude'),
        );
      }
      await _persistLogin();
      return;
    }
    throw ApiException(res.statusCode, _errorMessage(res));
  }

  Future<void> exchangeAppAuthTicket(
    String ticket, {
    String? deviceNonce,
  }) async {
    late http.Response res;
    try {
      res = await http
          .post(
            _uri('/api/app/auth-ticket/exchange'),
            headers: _headers(json: true),
            body: jsonEncode({'ticket': ticket, 'deviceNonce': ?deviceNonce}),
          )
          .timeout(_timeout);
    } catch (e) {
      throw ApiException(0, '無法連線到後端（$_baseUrl）：$e');
    }
    if (res.statusCode == 200) {
      _captureCookie(res);
      if (_cookie == null) {
        throw ApiException(
          200,
          trKey('mobileLegacyTheAppSignInResponseDidNotInclude'),
        );
      }
      await _persistLogin();
      return;
    }
    throw ApiException(res.statusCode, _errorMessage(res));
  }

  Future<void> logout() async {
    await NotificationCapturePlatform.endSession();
    try {
      await _send('POST', '/api/auth/logout');
    } catch (_) {}
    await _clearAuth();
    Sentry.logger.info(trKey('mobileLegacySignedOutAndClearedTheLocalSession'));
  }

  Future<Map<String, dynamic>> me() async {
    final body = await _getMap('/api/auth/me');
    return (body['user'] as Map).cast<String, dynamic>();
  }

  Future<void> updateDisplayName(String name) => _send(
    'PUT',
    '/api/account/settings/display-name',
    body: {'displayName': name},
  );

  /// 永久刪除目前登入的使用者帳號與所有資料。
  ///
  /// Provider-only accounts confirm deletion by entering the account email.
  /// 成功後清除本機 Cookie（等同登出）。
  Future<void> deleteMyAccount({required String confirmEmail}) async {
    await _send(
      'DELETE',
      '/api/account/settings/delete',
      body: {'confirmEmail': confirmEmail},
    );
    try {
      await NotificationCapturePlatform.clearUser(null);
    } catch (_) {
      // The server has already deleted the account and revoked every session.
    }
    await _clearAuth();
  }

  Future<Map<String, dynamic>> notificationCaptureConfiguration() =>
      _getMap('/api/app/notification-capture');

  Future<Map<String, dynamic>> authorizeNotificationCapture(String revision) =>
      _getMapFromSend(
        'PUT',
        '/api/app/notification-capture',
        body: {'revision': revision},
      );

  Future<void> revokeNotificationCapture() =>
      _send('DELETE', '/api/app/notification-capture');

  // ── 帳戶 ────────────────────────────────────────────────────

  Future<List<dynamic>> accounts() => _getList('/api/accounts');

  Future<void> createAccount(Map<String, dynamic> body) =>
      _send('POST', '/api/accounts', body: body);

  Future<void> updateAccount(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/accounts/$id', body: body);

  Future<void> deleteAccount(String id) => _send('DELETE', '/api/accounts/$id');

  /// 信用卡每期帳單明細（消費／實際繳款），需該卡已設結帳日。
  Future<Map<String, dynamic>> accountStatementCycles(
    String id, {
    int count = 12,
  }) => _getMap('/api/accounts/$id/cycles?count=$count');

  // ── 分類 ────────────────────────────────────────────────────

  Future<List<dynamic>> categories() => _getList('/api/categories');

  Future<void> createCategory(Map<String, dynamic> body) =>
      _send('POST', '/api/categories', body: body);

  Future<void> updateCategory(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/categories/$id', body: body);

  Future<void> deleteCategory(String id) =>
      _send('DELETE', '/api/categories/$id');

  // ── 交易 ────────────────────────────────────────────────────

  Future<({List<dynamic> items, int page, int pages})> transactions({
    String? dateFrom,
    String? dateTo,
    String? type,
    String? accountId,
    String? categoryId,
    String? categorySource,
    String? keyword,
    int page = 1,
    int pageSize = 100,
    bool includedInStats = false,
    bool includeLinkedInvoice = false,
  }) async {
    final q = <String, String>{'limit': '$pageSize', 'sort': 'date_desc'};
    if (includedInStats) q['includedInStats'] = '1';
    if (includeLinkedInvoice) q['includeLinkedInvoice'] = '1';
    if (dateFrom != null) q['dateFrom'] = dateFrom;
    if (dateTo != null) q['dateTo'] = dateTo;
    if (type != null && type != 'all') q['type'] = type;
    if (accountId != null && accountId.isNotEmpty) q['accountId'] = accountId;
    if (categoryId != null && categoryId.isNotEmpty) {
      q['categoryId'] = categoryId;
    }
    if (categorySource != null && categorySource.isNotEmpty) {
      q['categorySource'] = categorySource;
    }
    if (keyword != null && keyword.trim().isNotEmpty) {
      q['keyword'] = keyword.trim();
    }
    while (true) {
      q['page'] = '$page';
      final path = Uri(path: '/api/transactions', queryParameters: q);
      final response = await _send('GET', path.toString());
      if (response is List) return (items: response, page: 1, pages: 1);
      final items = response['data'] as List;
      final pages = (response['totalPages'] as int?) ?? 1;
      final last = pages < 1 ? 1 : pages;
      if (page <= last) return (items: items, page: page, pages: last);
      // A deletion on the final page can move the last record to an earlier page.
      page = last;
    }
  }

  Future<Map<String, dynamic>> createTransaction(Map<String, dynamic> body) =>
      _getMapFromSend('POST', '/api/transactions', body: body);

  Future<Map<String, dynamic>> invoiceDetail(String id) =>
      _getMap('/api/invoices/${Uri.encodeComponent(id)}');

  /// Adjust one invoice item's category only; allocation, voucher and the
  /// bound amount are left untouched by the server.
  Future<Map<String, dynamic>> updateInvoiceItemCategory(
    String invoiceId,
    String itemId,
    String? categoryId,
  ) => _getMapFromSend(
    'PATCH',
    '/api/invoices/${Uri.encodeComponent(invoiceId)}',
    body: {
      'itemCategories': [
        {'id': itemId, 'categoryId': categoryId},
      ],
    },
  );

  Future<Map<String, dynamic>> _getMapFromSend(
    String method,
    String path, {
    Object? body,
    Duration? timeout,
  }) async => (await _send(method, path, body: body, timeout: timeout) as Map)
      .cast<String, dynamic>();

  Future<void> updateTransaction(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/transactions/$id', body: body);

  Future<void> deleteTransaction(String id) =>
      _send('DELETE', '/api/transactions/$id');

  Future<Map<String, dynamic>> restoreAiCreatedTransaction(String id) =>
      _getMapFromSend('POST', '/api/transactions/$id/restore-ai-created');

  Future<Map<String, dynamic>> restoreAiNote(
    String id,
    num expectedUpdatedAt,
  ) => _getMapFromSend(
    'POST',
    '/api/transactions/$id/restore-ai-note',
    body: {'expectedUpdatedAt': expectedUpdatedAt},
  );

  Future<Map<String, dynamic>> getAiNoteSnapshot(String id) =>
      _getMapFromSend('GET', '/api/transactions/$id/restore-ai-note');

  Future<List<dynamic>> uploadTransactionPhotos(
    String transactionId,
    List<String> paths,
  ) async {
    if (paths.isEmpty) return [];
    _ensureLedgerWritable('/api/transactions/$transactionId/attachments');
    late http.Response res;
    try {
      final req = http.MultipartRequest(
        'POST',
        _uri('/api/transactions/$transactionId/attachments'),
      );
      req.headers.addAll(
        _headers(path: '/api/transactions/$transactionId/attachments'),
      );
      for (final path in paths) {
        req.files.add(
          await http.MultipartFile.fromPath(
            'photos',
            path,
            contentType: _imageContentType(path),
          ),
        );
      }
      final streamed = await req.send().timeout(_timeout);
      res = await http.Response.fromStream(streamed);
    } catch (e) {
      throw ApiException(0, '照片上傳失敗：$e');
    }

    if (res.statusCode == 401) {
      await _clearAuth();
      throw ApiException(
        401,
        trKey('mobileLegacyYourSessionExpiredSignInAgain'),
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(res.statusCode, _errorMessage(res));
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    return body is Map && body['attachments'] is List
        ? body['attachments'] as List
        : [];
  }

  /// 列出某筆交易已上傳的照片附件，回傳 `[{ id, filename, mimeType, byteSize,
  /// storage, createdAt, url }, ...]`。
  Future<List<dynamic>> listTransactionAttachments(String txId) async {
    final r = await _send('GET', '/api/transactions/$txId/attachments');
    return r is Map && r['attachments'] is List ? r['attachments'] as List : [];
  }

  /// 收據 OCR：只回傳草稿（status / draft / message），不寫入任何資料。
  /// 傳入本機影像 [imagePath]，或已上傳的 [transactionId] + [attachmentId]。
  Future<Map<String, dynamic>> receiptOcr({
    String? imagePath,
    String? transactionId,
    String? attachmentId,
  }) async {
    final body = <String, dynamic>{};
    if (imagePath != null) {
      body['imageBase64'] = base64Encode(await File(imagePath).readAsBytes());
      body['mimeType'] = _imageContentType(imagePath).mimeType;
    } else {
      body['transactionId'] = transactionId;
      body['attachmentId'] = attachmentId;
    }
    final r = await _send(
      'POST',
      '/api/transactions/receipt-ocr',
      body: body,
      timeout: const Duration(seconds: 60),
    );
    return r is Map<String, dynamic> ? r : <String, dynamic>{};
  }

  /// 刪除某筆交易的一張照片附件。
  Future<void> deleteTransactionAttachment(String txId, String attachmentId) =>
      _send('DELETE', '/api/transactions/$txId/attachments/$attachmentId');

  MediaType _imageContentType(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return MediaType('image', 'png');
    if (lower.endsWith('.webp')) return MediaType('image', 'webp');
    if (lower.endsWith('.gif')) return MediaType('image', 'gif');
    if (lower.endsWith('.heic')) return MediaType('image', 'heic');
    if (lower.endsWith('.heif')) return MediaType('image', 'heif');
    return MediaType('image', 'jpeg');
  }

  Future<void> transfer(Map<String, dynamic> body) =>
      _send('POST', '/api/transactions/transfer', body: body);

  // ── 儀表板 ──────────────────────────────────────────────────

  Future<Map<String, dynamic>> dashboard(String yearMonth) =>
      _getMap('/api/dashboard?yearMonth=$yearMonth');

  Future<Map<String, dynamic>> dashboardLayoutPreference() =>
      _getMap('/api/user/settings/dashboard');

  // ── 預算 ────────────────────────────────────────────────────

  Future<List<dynamic>> budgets(String yearMonth) =>
      _getList('/api/budgets?yearMonth=$yearMonth');

  Future<void> createBudget(Map<String, dynamic> body) =>
      _send('POST', '/api/budgets', body: body);

  Future<void> updateBudget(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/budgets/$id', body: body);

  Future<void> deleteBudget(String id) => _send('DELETE', '/api/budgets/$id');

  // ── 固定收支 ────────────────────────────────────────────────

  Future<List<dynamic>> recurring() => _getList('/api/recurring');

  Future<void> createRecurring(Map<String, dynamic> body) =>
      _send('POST', '/api/recurring', body: body);

  Future<void> deleteRecurring(String id) =>
      _send('DELETE', '/api/recurring/$id');

  Future<void> toggleRecurring(String id) =>
      _send('POST', '/api/recurring/$id/toggle');

  // ── 股票 ────────────────────────────────────────────────────

  Future<Map<String, dynamic>> stocks() => _getMap('/api/stocks');

  Future<void> createStock(Map<String, dynamic> body) =>
      _send('POST', '/api/stocks', body: body);

  Future<void> deleteStock(String id) => _send('DELETE', '/api/stocks/$id');

  Future<List<dynamic>> stockTransactions() =>
      _getList('/api/stock-transactions');

  Future<void> createStockTransaction(Map<String, dynamic> body) =>
      _send('POST', '/api/stock-transactions', body: body);

  Future<void> deleteStockTransaction(String id) =>
      _send('DELETE', '/api/stock-transactions/$id');

  Future<List<dynamic>> stockDividends() => _getList('/api/stock-dividends');

  // 從 TWSE 依持有期間自動同步股利，回傳 { synced, skipped, errors }。
  // 後端會逐年查詢並含節流延遲，故放寬逾時。
  Future<Map<String, dynamic>> syncStockDividends() async {
    final r = await _getMapFromSend(
      'POST',
      '/api/stock-dividends/sync',
      timeout: Duration(seconds: 120),
    );
    // synced/skipped/errors 為筆數統計，非金額/個資；記錄以利觀察同步成效。
    // 連線或非 2xx 失敗已由 _send 統一記錄，故此處只記成功結果。
    Sentry.logger.info(
      trKey('mobileLegacyDividendSyncCompleted'),
      attributes: {
        'sync.synced': SentryAttribute.int(_asCount(r['synced'])),
        'sync.skipped': SentryAttribute.int(_asCount(r['skipped'])),
        'sync.errors': SentryAttribute.int(_asCount(r['errors'])),
      },
    );
    return r;
  }

  Future<List<dynamic>> stockRealized() => _getList('/api/stock-realized');

  // 批次查詢所有持股最新股價（TWSE/TPEx 三段策略），回傳 { results: [...] }
  Future<Map<String, dynamic>> batchFetchStockPrices() =>
      _getMapFromSend('POST', '/api/stocks/batch-fetch');

  // 批次寫回現價，updates: [{ stockId, currentPrice, delisted? }]
  Future<Map<String, dynamic>> batchUpdateStockPrices(
    List<Map<String, dynamic>> updates,
  ) => _getMapFromSend(
    'POST',
    '/api/stocks/batch-price',
    body: {'updates': updates},
  );

  // ── 股票定期定額 ────────────────────────────────────────────

  /// 列出定期定額設定，回傳 `[{ id, stockId, symbol, stockName, amount,
  /// frequency, startDate, accountId, note, isActive, lastGenerated }, ...]`。
  Future<List<dynamic>> stockRecurring() => _getList('/api/stock-recurring');

  Future<void> createStockRecurring(Map<String, dynamic> body) =>
      _send('POST', '/api/stock-recurring', body: body);

  Future<void> updateStockRecurring(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/stock-recurring/$id', body: body);

  Future<void> deleteStockRecurring(String id) =>
      _send('DELETE', '/api/stock-recurring/$id');

  /// 切換定期定額啟用狀態，回傳 `{ isActive }`。
  Future<Map<String, dynamic>> toggleStockRecurring(String id) =>
      _getMapFromSend('PATCH', '/api/stock-recurring/$id/toggle');

  /// 立即處理到期的定期定額，回傳 `{ generated, skipped, postponed }`。
  Future<Map<String, dynamic>> processStockRecurring() =>
      _getMapFromSend('POST', '/api/stock-recurring/process');

  // ── 報表 ────────────────────────────────────────────────────

  Future<Map<String, dynamic>> reports({
    required String type,
    required String from,
    required String to,
  }) => _getMap('/api/reports?type=$type&from=$from&to=$to');

  // ── 匯率 ────────────────────────────────────────────────────

  Future<List<dynamic>> exchangeRates() => _getList('/api/exchange-rates');

  // ── 版本資訊 ────────────────────────────────────────────────

  /// 取得版本更新資訊（合併後端本機與遠端分支 changelog），回傳
  /// `{ currentVersion, latestVersion, releases: [{ version, date, title,
  /// type, changes: [{ tag, text }] }], ... }`。
  Future<Map<String, dynamic>> changelog({bool refresh = false}) =>
      _getMapFromSend('GET', '/api/changelog${refresh ? '?refresh=1' : ''}');

  // ── 固定收支（編輯） ────────────────────────────────────────
  Future<void> updateRecurring(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/recurring/$id', body: body);

  // ── 股票（編輯／刪除、股利 CRUD、設定） ─────────────────────
  Future<void> updateStock(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/stocks/$id', body: body);

  Future<void> updateStockTransaction(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/stock-transactions/$id', body: body);

  Future<void> createStockDividend(Map<String, dynamic> body) =>
      _send('POST', '/api/stock-dividends', body: body);

  Future<void> updateStockDividend(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/stock-dividends/$id', body: body);

  Future<void> deleteStockDividend(String id) =>
      _send('DELETE', '/api/stock-dividends/$id');

  Future<Map<String, dynamic>> stockSettings() =>
      _getMap('/api/stock-settings');

  Future<Map<String, dynamic>> updateStockSettings(Map<String, dynamic> body) =>
      _getMapFromSend('PUT', '/api/stock-settings', body: body);

  // ── 帳戶（信用卡還款） ──────────────────────────────────────
  Future<Map<String, dynamic>> creditCardRepayment(Map<String, dynamic> body) =>
      _getMapFromSend(
        'POST',
        '/api/accounts/credit-card-repayment',
        body: body,
      );

  /// 取得付款帳戶的還款卡片快照（US2／FR-007a：選定／改選付款帳戶時取一次）。
  Future<Map<String, dynamic>> getRepaymentCards(String accountId) =>
      _getMap('/api/accounts/$accountId/repayment-cards');

  /// 取得某次還款的分配摘要（含陳舊判定）。
  Future<Map<String, dynamic>> getRepaymentSummary(String summaryId) =>
      _getMap('/api/credit-card-repayment-summaries/$summaryId');

  // ── 使用者幣別設定 ──────────────────────────────────────────
  Future<Map<String, dynamic>> defaultCurrency() =>
      _getMap('/api/user/settings/default-currency');

  Future<Map<String, dynamic>> setDefaultCurrency(String currency) =>
      _getMapFromSend(
        'PUT',
        '/api/user/settings/default-currency',
        body: {'defaultCurrency': currency},
      );

  Future<Map<String, dynamic>> pinnedCurrencies() =>
      _getMap('/api/user/settings/pinned-currencies');

  Future<Map<String, dynamic>> setPinnedCurrencies(List<String> list) =>
      _getMapFromSend(
        'PUT',
        '/api/user/settings/pinned-currencies',
        body: {'pinnedCurrencies': list},
      );

  // ── 帳號安全 ────────────────────────────────────────────────
  Future<List<dynamic>> sessions() async {
    final r = await _send('GET', '/api/account/sessions');
    return r is Map && r['sessions'] is List ? r['sessions'] as List : [];
  }

  Future<void> revokeSession(String id) =>
      _send('DELETE', '/api/account/sessions/$id');

  Future<List<dynamic>> loginAudit() async {
    final r = await _send('GET', '/api/user/login-audit');
    return r is Map && r['logs'] is List ? r['logs'] as List : [];
  }

  Future<List<dynamic>> passkeys() async {
    final r = await _send('GET', '/api/account/passkeys');
    return r is Map && r['passkeys'] is List ? r['passkeys'] as List : [];
  }

  Future<void> renamePasskey(String id, String deviceName) => _send(
    'PUT',
    '/api/account/passkey/$id',
    body: {'deviceName': deviceName},
  );

  Future<void> deletePasskey(String id) =>
      _send('DELETE', '/api/account/passkey/$id');

  Future<void> unlinkGoogle() =>
      _send('DELETE', '/api/account/settings/google');

  // ── 共享帳本（issue #281）────────────────────────────────────
  /// 列出目前仍是成員的帳本（含角色），同時更新目前帳本的唯讀狀態。
  Future<List<dynamic>> ledgers() async {
    final rows = await _send('GET', '/api/ledgers');
    if (rows is! List) throw const FormatException('Invalid ledger list');
    updateLedgerRoleState(rows);
    return rows;
  }

  /// 只有成功載入清單，且期間沒有另選帳本時，才回到個人帳本。
  Future<bool> resetMissingActiveLedger(
    String expectedId,
    List<dynamic> ledgers,
  ) async {
    if (expectedId.isEmpty || expectedId != _activeLedgerId) return false;
    if (ledgers.any(
      (ledger) => ledger is Map && '${ledger['id'] ?? ''}' == expectedId,
    )) {
      return false;
    }
    await setActiveLedgerId('');
    return true;
  }

  /// 向伺服器重新確認目前帳本的角色並回傳是否唯讀。冷啟動後旗標尚未載入
  /// （[init] 只還原帳本 id），Siri／Widget 交接與離線草稿送出前都要先呼叫。
  /// 查詢失敗（離線等）時維持目前旗標，實際寫入仍由伺服器把關。
  Future<bool> refreshLedgerRole() async {
    if (_activeLedgerId.isEmpty) {
      _activeLedgerReadOnly.value = false;
      return false;
    }
    try {
      await ledgers();
    } catch (_) {}
    return _activeLedgerReadOnly.value;
  }

  /// 依帳本清單更新目前帳本的唯讀狀態；選取的帳本已不在清單中時視為
  /// 個人帳本（可寫），避免殘留的 viewer 狀態永久鎖住寫入。
  void updateLedgerRoleState(List<dynamic> rows) {
    final active = _activeLedgerId;
    if (active.isEmpty) {
      _activeLedgerReadOnly.value = false;
      return;
    }
    final selected = rows
        .where((e) => e is Map && '${e['id'] ?? ''}' == active)
        .toList();
    _activeLedgerReadOnly.value =
        selected.isNotEmpty &&
        '${(selected.first as Map)['role'] ?? ''}' == 'viewer';
  }

  /// 建立空白共享帳本。
  Future<Map<String, dynamic>> createLedger(String name) =>
      _getMapFromSend('POST', '/api/ledgers', body: {'name': name});

  /// 接受邀請（token 來自邀請信連結／深層連結）。
  Future<Map<String, dynamic>> acceptLedgerInvitation(String token) =>
      _getMapFromSend(
        'POST',
        '/api/ledgers/invitations/accept',
        body: {'token': token},
      );

  /// 帳本成員清單。
  Future<Map<String, dynamic>> ledgerMembers(String ledgerId) =>
      _getMap('/api/ledgers/${Uri.encodeComponent(ledgerId)}/members');

  /// 離開共享帳本（owner 需先移交）。
  Future<void> leaveLedger(String ledgerId) =>
      _send('POST', '/api/ledgers/${Uri.encodeComponent(ledgerId)}/leave');

  // ── 定期報表通知排程 ────────────────────────────────────────
  Future<List<dynamic>> reportSchedules() async {
    final r = await _send('GET', '/api/user/report-schedules');
    return r is List ? r : [];
  }

  Future<void> createReportSchedule(Map<String, dynamic> body) =>
      _send('POST', '/api/user/report-schedules', body: body);

  Future<void> updateReportSchedule(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/user/report-schedules/$id', body: body);

  Future<void> deleteReportSchedule(String id) =>
      _send('DELETE', '/api/user/report-schedules/$id');

  // ── 管理員：系統設定 ────────────────────────────────────────
  /// 取得系統設定（僅管理員）。回傳 `{ publicRegistration,
  /// allowedRegistrationEmails, adminIpAllowlist, routeAuditMode,
  /// transactionPhotoStorage, transactionPhotoMaxBytes, stockAutoUpdateEnabled,
  /// stockAutoUpdateIntervalMin, stockAutoUpdateLastRun, stockAutoUpdateLastSummary }`。
  Future<Map<String, dynamic>> adminSystemSettings() =>
      _getMap('/api/admin/system-settings');

  /// 更新系統設定（僅超級管理員）。只送要改的欄位。
  Future<Map<String, dynamic>> updateAdminSystemSettings(
    Map<String, dynamic> body,
  ) => _getMapFromSend('PUT', '/api/admin/system-settings', body: body);

  // ── 管理員：使用者管理 ──────────────────────────────────────
  /// 列出所有使用者（僅管理員）。
  Future<List<dynamic>> adminUsers() async {
    final r = await _send('GET', '/api/admin/users');
    return r is List ? r : [];
  }

  /// 切換管理員角色（僅管理員）。body: { isAdmin, adminRole? }。
  Future<Map<String, dynamic>> adminUpdateUserRole(
    String id,
    Map<String, dynamic> body,
  ) => _getMapFromSend('PUT', '/api/admin/users/$id', body: body);

  /// 刪除使用者（僅管理員）。
  Future<void> adminDeleteUser(String id) =>
      _send('DELETE', '/api/admin/users/$id');

  // ── 管理員：登入稽核 ────────────────────────────────────────
  /// 管理員登入稽核（僅管理員）。回傳 `{ logs: [...] }`。
  Future<List<dynamic>> adminLoginAudit() async {
    final r = await _send('GET', '/api/admin/login-audit?scope=all');
    return r is Map && r['logs'] is List ? r['logs'] as List : [];
  }

  // ── 管理員：維運動作 ────────────────────────────────────────
  /// 立即觸發一次股價更新（略過交易時段閘門，僅管理員）。
  Future<Map<String, dynamic>> adminRunStockPriceUpdate() =>
      _getMapFromSend('POST', '/api/admin/stock-price-update/run-now');

  /// 重新壓縮 S3 交易照片（僅管理員）。
  Future<Map<String, dynamic>> adminCompressTransactionPhotos() =>
      _getMapFromSend('POST', '/api/admin/transaction-photos/compress');

  /// 批次加密既有明文交易照片（僅管理員）。
  Future<Map<String, dynamic>> adminEncryptTransactionPhotos() =>
      _getMapFromSend('POST', '/api/admin/transaction-photos/encrypt');

  /// 伺服器時間快照（僅管理員）。
  Future<Map<String, dynamic>> adminServerTime() =>
      _getMap('/api/admin/server-time');

  /// NTP 同步伺服器時間（僅管理員）。
  Future<Map<String, dynamic>> adminNtpSync() =>
      _getMapFromSend('POST', '/api/admin/server-time/ntp-sync');
}
