import 'dart:async';
import 'dart:convert';
import 'dart:io'
    show File, FileMode, FileSystemException, HttpClient, SocketException;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;
import 'package:http_parser/http_parser.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/transactions_api.dart';
import 'app_widget_sync.dart';
import 'play_integrity.dart';
import 'platform/app_link_service.dart' show SignInCancelled;
import 'platform/platform_info.dart';
import 'platform/deep_link_service.dart';
import 'platform/exchange_folder.dart';
import 'platform/file_exchange.dart' show FileTrouble;
import 'platform/notification_capture.dart';
import 'platform/push_service.dart';
import 'platform/secure_store.dart';
import 'platform/widget_snapshot_service.dart';
import 'offline/form_draft_store.dart';
import 'offline/home_cache.dart';
import 'offline/offline_draft_core.dart' show isPersonalLedgerId;
import 'offline/offline_draft_store.dart';
import 'l10n.dart';
import 'ledger_changes.dart';
import 'ledger_clock.dart';
import 'ledger_invites.dart';

part 'api/renew_login.dart';
part 'api/transport.dart';

/// API 呼叫失敗時拋出，保留伺服器提供的錯誤訊息。
class ApiException implements Exception {
  final int statusCode;
  final String message;

  /// 伺服器給程式看的原因，例如 `ledger_has_members`。沒有時是空字串。
  final String code;

  /// 帳本已經刪掉，或自己被移出。這時 [statusCode] 是 403。
  static const ledgerGone = 'LedgerGone';

  /// 要先確認是本人（五分鐘內登入過）才能做，這一次什麼都還沒做。
  final bool reauthRequired;

  /// 伺服器還沒有這個功能：App 比伺服器新。不是資料不見，也不是沒有權限。
  final bool serverOld;

  /// 還原整站做到一半失敗時，還原以前的副本放在伺服器的哪裡。
  final String? snapshotPath;

  /// 送出的檔案裡，伺服器看不懂的每一列。
  final List<({int? line, String reason})> badRows;

  ApiException(
    this.statusCode,
    this.message, {
    this.code = '',
    this.reauthRequired = false,
    this.serverOld = false,
    this.snapshotPath,
    this.badRows = const [],
  });

  @override
  String toString() => message;
}

/// 帳本清單裡的一本。
typedef KnownLedger = ({String name, bool readOnly});

/// An operation belongs to one login, including while it waits on local work.
/// Renewing that login keeps this identity; signing out or signing in replaces it.
class ApiSession {
  const ApiSession._(this._generation, this._signedIn);

  final int _generation;
  final bool _signedIn;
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
    '/api/home',
    '/api/goals',
    '/api/repayment-plans',
    '/api/net-worth',
    '/api/budgets',
    '/api/recurring',
    '/api/reports',
    '/api/transactions',
    '/api/tags',
    '/api/imports/progress',
    '/api/stocks',
    '/api/stock-transactions',
    '/api/stock-dividends',
    '/api/stock-recurring',
    '/api/stock-realized',
    '/api/stock-realized-pl',
    '/api/stock-performance',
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

  /// 目前的帳本換了就通知。不管在哪一頁換的，主畫面和帶著條件打開的清單都聽這個。
  ValueListenable<String> get activeLedgerChanges => _activeLedgerChanges;
  final _activeLedgerChanges = ValueNotifier<String>('');

  /// 最近一次讀到的帳本清單，還沒讀到或登出後是空的。畫面用它寫帳本名稱，不用每頁都問。
  ValueListenable<List<dynamic>> get ledgerRows => _ledgerRows;
  final _ledgerRows = ValueNotifier<List<dynamic>>(const []);

  /// 這個請求屬於哪本帳：[inLedger] 裡是指定的那本，其餘是目前選的。
  String get requestLedgerId =>
      Zone.current[ledgerZone] as String? ?? _activeLedgerId;

  static final _sessionZone = Object();

  ApiSession captureSession() =>
      Zone.current[_sessionZone] as ApiSession? ??
      ApiSession._(_loginCount, isLoggedIn);

  void _ensureSession(ApiSession session) {
    if (session._generation != _loginCount || session._signedIn != isLoggedIn) {
      throw ApiException(
        401,
        trKey('mobileLegacyYourSessionExpiredSignInAgain'),
      );
    }
  }

  /// Requests after an await retain this ledger and login. A saved form can pass
  /// its original [session] even when it starts another operation later.
  T inLedger<T>(String ledgerId, T Function() body, {ApiSession? session}) =>
      runZoned(
        body,
        zoneValues: {
          ledgerZone: ledgerId,
          _sessionZone: session ?? captureSession(),
        },
      );

  bool get activeLedgerReadOnly => _activeLedgerReadOnly.value;

  ValueListenable<bool> get activeLedgerReadOnlyChanges =>
      _activeLedgerReadOnly;

  /// 目前是不是個人帳本。沒選過帳本時是空字串，選過之後是 `personal:<使用者>`。
  bool get isPersonalLedger =>
      _activeLedgerId.isEmpty || _activeLedgerId.startsWith('personal:');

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

  /// 上一次是伺服器不再承認這個登入（太久沒用、被移除、帳號停用），不是自己登出。
  /// 登入頁用來說明為什麼要再登入一次。
  bool get sessionLapsed => _sessionLapsed;
  bool _sessionLapsed = false;

  /// 顯示受認證保護的媒體（如交易照片）時，提供給 `Image.network` 的標頭。
  /// `/file` 端點走與一般 GET 相同的 Cookie 認證。
  Map<String, String> mediaHeaders() => _headers(path: '/api/transactions');

  /// 交易附件原圖的完整 URL，供 `Image.network` 搭配 [mediaHeaders] 載入。
  String attachmentFileUrl(String txId, String attachmentId) =>
      '$_baseUrl/api/transactions/$txId/attachments/$attachmentId/file';

  Future<void> init() async {
    _loginCount++;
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
    _activeLedgerChanges.value = _activeLedgerId;
    if (_cookie == null) await NotificationCapturePlatform.endSession();
    authState.value = isLoggedIn;
  }

  /// 切換帳本並持久化；呼叫端切換後必須重新載入畫面資料（見 LedgerScreen）。
  Future<void> setActiveLedgerId(
    String ledgerId, {
    bool readOnly = false,
  }) async {
    final (before, beforeReadOnly) = (_activeLedgerId, activeLedgerReadOnly);
    final changed = before != ledgerId;
    _activeLedgerId = ledgerId;
    _activeLedgerReadOnly.value = readOnly;
    try {
      final p = await SharedPreferences.getInstance();
      if (ledgerId.isEmpty) {
        await p.remove(_kActiveLedger);
      } else {
        await p.setString(_kActiveLedger, ledgerId);
      }
    } catch (_) {
      // 沒換成。畫面都還是原本那本帳，之後的請求也要留在那本。
      if (_activeLedgerId == ledgerId) {
        _activeLedgerId = before;
        _activeLedgerReadOnly.value = beforeReadOnly;
      }
      rethrow;
    }
    if (changed) {
      // 切換帳本時清除 iOS Widget 快照：快照只反映個人帳本，切到共享帳本
      // 後不能繼續顯示另一個帳本的收支金額（計畫書 5.3）。
      await WidgetSnapshotService.clear();
      // 都存好了才通知，聽到的畫面會馬上重新讀取。
      _activeLedgerChanges.value = _activeLedgerId;
      ledgerChanges.value++;
    }
  }

  /// 登出時回到個人帳本，避免下一位使用者沿用前一位的共享帳本選取。
  Future<void> clearActiveLedger() async {
    _ledgerRows.value = const [];
    _activeLedgerId = '';
    _activeLedgerReadOnly.value = false;
    final p = await SharedPreferences.getInstance();
    await p.remove(_kActiveLedger);
    _activeLedgerChanges.value = _activeLedgerId;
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
    // 唯讀旗標只說明目前選的帳本；別本帳由伺服器判斷。
    if (requestLedgerId != _activeLedgerId) return;
    if (activeLedgerReadOnly && isLedgerDataPath(path)) {
      throw ApiException(403, trKey('ledgerReadOnlyNotice'));
    }
  }

  Map<String, String> _headers({bool json = false, String path = ''}) {
    _ensureSession(captureSession());
    return {
      if (json) 'Content-Type': 'application/json',
      // 只有記帳資料端點帶帳本範圍；未選取帳本（個人帳本）時完全不帶標頭。
      if (requestLedgerId.isNotEmpty && isLedgerDataPath(path))
        ledgerHeader: requestLedgerId,
      // 後端對帶 cookie 的寫入請求做 CSRF 來源檢查（middleware）。原生 App 不會
      // 自動帶 Origin，缺少時 isOriginAllowed('') 會回 false → 403。送出與後端
      // 同源的 Origin 讓寫入操作通過 CSRF 防護。
      'Origin': _baseUrl,
      'User-Agent': _userAgent,
      if (_appDeviceId != null && _appDeviceId!.isNotEmpty)
        'X-AssetPilot-Device-Id': _appDeviceId!,
      'Cookie': ?_cookie,
    };
  }

  static String? _cookieOf(http.Response res) {
    final raw = res.headers['set-cookie'];
    if (raw == null) return null;
    final m = RegExp(r'authToken=([^;,\s]+)').firstMatch(raw);
    return m == null ? null : 'authToken=${m.group(1)}';
  }

  Future<void> _persistCookie() async {
    if (_cookie == null) {
      await SecureStore.delete(_kCookie);
    } else {
      await SecureStore.write(_kCookie, _cookie!);
    }
  }

  Future<void> _clearAuth() async {
    _loginCount++;
    _cookie = null;
    await NotificationCapturePlatform.endSession();
    await _persistCookie();
    // 不等 Google 或 Apple 回應，登出不能因此變慢。
    unawaited(PushService.instance.silence());
    LedgerInvites.instance.clear();
    authState.value = isLoggedIn;
    _knownLedgers.value = null;
    await clearActiveLedger();
    await AppWidgetSync.clearDashboard();
    // 清除 iOS Widget 快照，避免登出後桌面仍顯示上一個帳號的收支金額。
    await WidgetSnapshotService.clear();
    // 清除尚未被主畫面接走的捷徑輸入（計畫書 5.2 步驟 7）。
    // 未清除的話，上一個帳號收到的 `assetpilot://transaction/new`
    // 會在下一個帳號登入後被取出，等於把別人的輸入帶進新帳號。
    await DeepLinkService.instance.clearPending();
    await OfflineDraftStore.clearRememberedUserId();
    await HomeCache.clear();
    await LedgerClock.forget();
  }

  /// 收下伺服器給的登入。[abandoned] 是使用者已經按了取消：這時不能留在手機上，
  /// 也要請伺服器登出，不然畫面說取消了，之後卻自己登入。
  /// [renewal] 是同一個人重新確認身分，見 `api/renew_login.dart`。
  Future<void> _acceptLogin(
    http.Response res, {
    required String missing,
    bool Function()? abandoned,
    LoginRenewal? renewal,
  }) async {
    if (renewal != null) {
      return _renew(res, renewal, missing: missing, abandoned: abandoned);
    }
    final given = _cookieOf(res);
    if (given == null && _cookie == null) throw ApiException(200, missing);
    final cookie = given ?? _cookie!;
    bool dropped() => given != null && (abandoned?.call() ?? false);
    if (!dropped()) {
      _cookie = cookie;
      _loginCount++;
      _sessionLapsed = false;
      await NotificationCapturePlatform.endSession();
      await _persistCookie();
      if (!dropped()) {
        authState.value = isLoggedIn;
        return;
      }
      // 存到一半才按取消。這時可能已經換另一種方式登入，那一個要留著。
      if (_cookie == cookie) {
        _cookie = null;
        _loginCount++;
        await _persistCookie();
      }
    }
    await _revoke(cookie);
    throw const SignInCancelled();
  }

  /// 請伺服器登出 [cookie] 這個登入，不影響手機上現在的登入。
  Future<void> _revoke(String cookie) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final res = await http
            .post(
              _uri('/api/auth/logout'),
              headers: {..._headers(), 'Cookie': cookie},
            )
            .timeout(_timeout);
        if (res.statusCode < 500) return;
      } catch (_) {
        // 連不上就再試一次。手機上已經沒有這個登入了。
      }
    }
  }

  /// 第幾次登入。登出再登入就不同，用來分辨途中是不是換了人。
  int get loginCount => _loginCount;
  int _loginCount = 0;

  /// [sent] 是送出請求時的登入。401 說的是那一個，之後重新登入過就不能清掉新的。
  Future<void> _sessionRejected(String? sent) async {
    if (sent != _cookie) return;
    if (isLoggedIn) _sessionLapsed = true;
    await _clearAuth();
  }

  /// 有可能其實已經存到：逾時或伺服器出錯。其他的 4xx 是確定沒有存。
  static bool _maybeSaved(int statusCode) =>
      statusCode == 408 || statusCode >= 500;

  /// 統一發送請求，回傳已解碼的 JSON（Map 或 List）。
  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Duration? timeout,
  }) async {
    final session = captureSession();
    _ensureSession(session);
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
    String? sentCookie;
    final uri = _uri(path);
    final pinnedHeaders = _headers(json: hasBody, path: path);
    final encoded = hasBody ? jsonEncode(body) : null;
    for (var attempt = 0; ; attempt++) {
      _ensureSession(session);
      // A renewal may replace this login's cookie while a GET waits to retry.
      // Keep the original URI/ledger, and only refresh credentials after the
      // captured session has been checked. A different login cannot reach here.
      sentCookie = _cookie;
      final headers = {...pinnedHeaders}..remove('Cookie');
      if (sentCookie != null) headers['Cookie'] = sentCookie;
      try {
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
        // 沒收到回應的寫入可能已經成功，畫面也要重讀。
        if (method != 'GET' && _changesLedger(path)) ledgerChanges.value++;
        throw ApiException(0, '無法連線到後端（$_baseUrl）：$e');
      }

      _ensureSession(session);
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
      await _sessionRejected(sentCookie);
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
      if (method != 'GET' &&
          _maybeSaved(res.statusCode) &&
          _changesLedger(path)) {
        ledgerChanges.value++;
      }
      throw _failure(res, path);
    }
    if (method != 'GET' && _changesLedger(path)) ledgerChanges.value++;
    return res.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(res.bodyBytes));
  }

  /// 這個寫入會不會改到帳。辨識收據只回傳內容，沒有存任何東西。
  static bool _changesLedger(String path) =>
      isLedgerDataPath(path) && path != '/api/transactions/receipt-ocr';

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

  /// v7.0.1 還沒有的路徑。它們自己只有在帳本不能看時才會回 404。
  static const _newPaths = {
    '/api/home',
    '/api/net-worth',
    '/api/user/settings/home',
  };

  /// 伺服器不認得的路徑，回的是 404 網頁；路徑對、方法不對是 405。
  /// 資料不在了的 404 一定是 JSON，會說是什麼不在。
  static bool _missingApi(int status, Object? body, String path) =>
      status == 405 ||
      status == 404 &&
          (body is! Map ||
              _newPaths.contains(path.split('?').first) &&
                  !'${body['error']}'.contains('帳本'));

  /// 不是成員時，伺服器回的也是 404，只有說明不同。各頁刪除時把 404 當成「那一筆
  /// 已經不在了」，照原樣交出去就會說成「已刪除」，其實什麼都沒有做，所以改成 403。
  static const _notMember = '找不到帳本或沒有存取權';

  ApiException _failure(http.Response res, [String path = '']) {
    Object? body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      // 不是 JSON 時只有狀態碼。
    }
    if (res.statusCode == 404 &&
        isLedgerDataPath(path) &&
        body is Map &&
        body['error'] == _notMember) {
      return ApiException(403, _notMember, code: ApiException.ledgerGone);
    }
    final code = body is Map ? body['code'] ?? body['error'] : null;
    return ApiException(
      res.statusCode,
      _errorMessage(res),
      code: code is String && code.runes.every((c) => c < 0x80) ? code : '',
      reauthRequired: body is Map && body['reauthRequired'] == true,
      serverOld: _missingApi(res.statusCode, body, path),
      snapshotPath: switch (body) {
        {'beforeRestorePath': final String at} => at,
        _ => null,
      },
      badRows: [
        if (body case {'errors': final List<dynamic> rows})
          for (final row in rows)
            if (row case {'reason': final String reason})
              (
                line: row['line'] is int ? row['line'] as int : null,
                reason: reason,
              ),
      ],
    );
  }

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

  /// 後端設定的 Apple Service ID（`aud`）；後端未設定時回傳 null。
  Future<String?> appleClientId() async {
    try {
      final cfg = await config();
      final id = cfg['appleClientId'];
      if (cfg['appleEnabled'] == true && id is String && id.isNotEmpty) {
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
    bool Function()? abandoned,
    LoginRenewal? renewal,
  }) async {
    final integrity = await _integrityFields();
    if (abandoned?.call() ?? false) throw const SignInCancelled();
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
              // 選到別的 Google 帳號時，伺服器只會拒絕，不會建立新帳號。
              'sameUser': ?renewal?.userId,
              ...integrity,
            }),
          )
          .timeout(_timeout);
    } catch (e) {
      throw ApiException(0, '無法連線到後端（$_baseUrl）：$e');
    }
    if (res.statusCode == 200) {
      return _acceptLogin(
        res,
        missing: trKey('mobileLegacyTheGoogleSignInResponseDidNotInclude'),
        abandoned: abandoned,
        renewal: renewal,
      );
    }
    if (renewal != null && res.body.contains('"other_account"')) {
      throw const OtherAccount();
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
    required String authorizationCode,
    required String state,
    required String bindingToken,
  }) async {
    await _send(
      'POST',
      '/api/account/link-apple',
      body: {
        'identityToken': identityToken,
        'authorizationCode': authorizationCode,
        'state': state,
        'bindingToken': bindingToken,
      },
    );
  }

  /// 解除 Apple 登入綁定。
  Future<void> appleUnlink() async {
    await _send('POST', '/api/account/unlink-apple');
  }

  /// 以 Apple 身分令牌換取登入 session。
  Future<void> appleLogin({
    required String identityToken,
    required String authorizationCode,
    required String state,
    required String bindingToken,
    String? fullName,
    String? turnstileToken,
    bool Function()? abandoned,
    LoginRenewal? renewal,
  }) async {
    if (abandoned?.call() ?? false) throw const SignInCancelled();
    final client = testClientFactory?.call() ?? http.Client();
    late http.Response res;
    try {
      res = await client
          .post(
            _uri('/api/auth/apple'),
            headers: _headers(json: true),
            body: jsonEncode({
              'identityToken': identityToken,
              'authorizationCode': authorizationCode,
              'state': state,
              'bindingToken': bindingToken,
              if (fullName != null && fullName.isNotEmpty) 'fullName': fullName,
              'turnstileToken': ?turnstileToken,
              if (renewal != null) 'sameUser': renewal.userId,
            }),
          )
          .timeout(_timeout);
    } catch (e) {
      throw ApiException(0, '無法連線到後端（$_baseUrl）：$e');
    } finally {
      client.close();
    }
    if (res.statusCode == 200) {
      return _acceptLogin(
        res,
        missing: trKey('authErrorsLoginFailed'),
        abandoned: abandoned,
        renewal: renewal,
      );
    }
    if (renewal != null && res.body.contains('"other_account"')) {
      throw const OtherAccount();
    }
    throw ApiException(res.statusCode, _errorMessage(res));
  }

  Future<void> exchangeAppAuthTicket(
    String ticket, {
    String? deviceNonce,
    bool Function()? abandoned,
    LoginRenewal? renewal,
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
      return _acceptLogin(
        res,
        missing: trKey('mobileLegacyTheAppSignInResponseDidNotInclude'),
        abandoned: abandoned,
        renewal: renewal,
      );
    }
    throw ApiException(res.statusCode, _errorMessage(res));
  }

  Future<void> logout() async {
    await NotificationCapturePlatform.endSession();
    try {
      await _send('POST', '/api/auth/logout');
    } catch (_) {}
    _sessionLapsed = false;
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
    final userId = await OfflineDraftStore.readRememberedUserId();
    if (userId != null) await FormDraftStore.clearUser(userId);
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

  /// 回傳新增的帳戶。有送 `clientRef` 時另外有 `inserted`，false 是上一次就存好的那一個。
  Future<Map<String, dynamic>> createAccount(Map<String, dynamic> body) =>
      _getMapFromSend('POST', '/api/accounts', body: body);

  Future<void> updateAccount(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/accounts/$id', body: body);

  /// 單一帳戶。`referenceCount` 是用到它的交易筆數；餘額是整數，不要拿來顯示。
  Future<Map<String, dynamic>> accountDetail(String id) =>
      _getMap('/api/accounts/${Uri.encodeComponent(id)}');

  Future<void> deleteAccount(String id, {num? expectedUpdatedAt}) =>
      _deleteSeen('/api/accounts/$id', expectedUpdatedAt);

  /// [version] 是畫面上那一版。別的裝置剛改過時伺服器會回 409，不會刪掉。
  Future<void> _deleteSeen(String path, num? version) => _send(
    'DELETE',
    path,
    body: version == null ? null : {'expectedUpdatedAt': version},
  );

  /// 每個月底的餘額，最後一點是今天。舊的伺服器沒有這個路徑，會丟出錯誤。
  Future<Map<String, dynamic>> accountHistory(String id, {int months = 12}) =>
      _getMap(
        '/api/accounts/${Uri.encodeComponent(id)}/history?months=$months',
      );

  /// 信用卡每期帳單明細（消費／實際繳款），需該卡已設結帳日。
  Future<Map<String, dynamic>> accountStatementCycles(
    String id, {
    int count = 12,
  }) => _getMap('/api/accounts/$id/cycles?count=$count');

  // ── 分類 ────────────────────────────────────────────────────

  /// [usage] 會多出每個分類用了幾筆（`usedCount`、`usedThisYear`），舊的伺服器沒有。
  Future<List<dynamic>> categories({bool usage = false}) =>
      _getList(usage ? '/api/categories?usage=1' : '/api/categories');

  /// 存一層的順序。[scope] 是 `parents:expense`、`parents:income` 或 `children:<父分類>`。
  Future<void> reorderCategories(String scope, List<String> ids) => _send(
    'POST',
    '/api/categories/reorder',
    body: {
      'scope': scope,
      'items': [
        for (final (index, id) in ids.indexed)
          {'id': id, 'sortOrder': index + 1},
      ],
    },
  );

  /// 加回刪掉的預設分類，回傳 `{ ok, restored }`。
  Future<Map<String, dynamic>> restoreDefaultCategories() =>
      _getMapFromSend('POST', '/api/categories/restore-defaults');

  Future<void> createCategory(Map<String, dynamic> body) =>
      _send('POST', '/api/categories', body: body);

  Future<void> updateCategory(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/categories/$id', body: body);

  Future<void> deleteCategory(String id) =>
      _send('DELETE', '/api/categories/$id');

  // ── 交易 ────────────────────────────────────────────────────

  /// 符合條件的交易，新的在前。交易清單的條件比較多，用 `TxFilter`。
  Future<TransactionPage> transactions({
    String? dateFrom,
    String? dateTo,
    String? type,
    String? accountId,
    String? categoryId,
    String? keyword,
    int page = 1,
    int pageSize = 100,
    bool includeLinkedInvoice = false,
    bool mergeTransfers = false,
  }) {
    final q = {'sort': 'date_desc'};
    if (mergeTransfers) q['mergeTransfers'] = '1';
    if (includeLinkedInvoice) q['includeLinkedInvoice'] = '1';
    if (dateFrom != null) q['dateFrom'] = dateFrom;
    if (dateTo != null) q['dateTo'] = dateTo;
    if (type != null && type != 'all') q['type'] = type;
    if (accountId != null && accountId.isNotEmpty) q['accountId'] = accountId;
    if (categoryId != null && categoryId.isNotEmpty) {
      q['categoryId'] = categoryId;
    }
    if (keyword != null && keyword.trim().isNotEmpty) {
      q['keyword'] = keyword.trim();
    }
    return transactionPage(q, page: page, limit: pageSize);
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

  Future<Map<String, dynamic>> transactionDetail(String id) =>
      _getMap('/api/transactions/${Uri.encodeComponent(id)}');

  /// 一次最多 500 筆。[versions] 是每一筆看到的 `updatedAt`，別的裝置改過時整批都不執行。
  Future<Map<String, dynamic>> batchUpdateTransactions(
    Map<String, num> versions,
    Map<String, dynamic> fields,
  ) => _getMapFromSend(
    'POST',
    '/api/transactions/batch-update',
    body: {
      'ids': versions.keys.toList(),
      'fields': fields,
      'expected_updated_at': _knownVersions(versions),
    },
  );

  /// 連同手續費、轉帳的另一筆與照片一起刪除。
  Future<Map<String, dynamic>> batchDeleteTransactions(
    Map<String, num> versions,
  ) => _getMapFromSend(
    'POST',
    '/api/transactions/batch-delete',
    body: {
      'ids': versions.keys.toList(),
      'expected_updated_at': _knownVersions(versions),
    },
  );

  Map<String, num> _knownVersions(Map<String, num> versions) => {
    for (final MapEntry(:key, :value) in versions.entries)
      if (value > 0) key: value,
  };

  Future<Map<String, dynamic>> batchTagTransactions(
    List<String> ids,
    List<String> tagIds, {
    required bool add,
  }) => _getMapFromSend(
    'POST',
    '/api/transactions/batch-tags',
    body: {'ids': ids, 'tagIds': tagIds, 'action': add ? 'add' : 'remove'},
  );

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
    final session = captureSession();
    _ensureSession(session);
    _ensureLedgerWritable('/api/transactions/$transactionId/attachments');
    final sentCookie = _cookie;
    var sent = false;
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
      _ensureSession(session);
      sent = true;
      final streamed = await req.send().timeout(_timeout);
      res = await http.Response.fromStream(streamed);
    } catch (e) {
      // 沒收到回應的照片可能已經存好，畫面也要重讀。
      if (sent) ledgerChanges.value++;
      if (e is ApiException) rethrow;
      throw ApiException(0, '照片上傳失敗：$e');
    }

    _ensureSession(session);
    if (res.statusCode == 401) {
      await _sessionRejected(sentCookie);
      throw ApiException(
        401,
        trKey('mobileLegacyYourSessionExpiredSignInAgain'),
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      if (_maybeSaved(res.statusCode)) ledgerChanges.value++;
      throw ApiException(res.statusCode, _errorMessage(res));
    }
    ledgerChanges.value++;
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
    final session = captureSession();
    final body = <String, dynamic>{};
    if (imagePath != null) {
      body['imageBase64'] = base64Encode(await File(imagePath).readAsBytes());
      body['mimeType'] = _imageContentType(imagePath).mimeType;
    } else {
      body['transactionId'] = transactionId;
      body['attachmentId'] = attachmentId;
    }
    _ensureSession(session);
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

  /// 轉帳會記成轉出、轉入兩筆，回傳 `{ transferOut, transferIn }`。
  Future<Map<String, dynamic>> transfer(Map<String, dynamic> body) async {
    final reply = await _send('POST', '/api/transactions/transfer', body: body);
    return reply is Map<String, dynamic> ? reply : const {};
  }

  // ── 標籤 ────────────────────────────────────────────────────

  /// 這本帳本的標籤 `[{ id, name, color, isActive }]`，包含停用的。
  Future<List<dynamic>> tags() => _getList('/api/tags');

  Future<Map<String, dynamic>> createTag(String name) =>
      _getMapFromSend('POST', '/api/tags', body: {'name': name});

  /// 帳本時區現在的日期與時間：`today` 是 YYYY-MM-DD，`hour` 是有小數的小時。
  Future<Map<String, dynamic>> ledgerNow() => _getMap('/api/home');

  // ── 儀表板 ──────────────────────────────────────────────────

  Future<Map<String, dynamic>> dashboard(String yearMonth) =>
      _getMap('/api/dashboard?yearMonth=$yearMonth');

  // ── 首頁 ────────────────────────────────────────────────────

  /// 首頁一次要用的全部數字。沒給月份就是使用者時區的這個月。
  Future<Map<String, dynamic>> home([String? yearMonth]) => yearMonth == null
      ? ledgerNow()
      : _getMap('/api/home?yearMonth=$yearMonth');

  /// 每個月底的總資產，最後一點是現在。
  Future<Map<String, dynamic>> netWorth({int months = 12}) =>
      _getMap('/api/net-worth?months=$months');

  // ── 目標與貸款 ──────────────────────────────────────────────

  Future<List<dynamic>> goals() => _getList('/api/goals');

  Future<void> createGoal(Map<String, dynamic> body) =>
      _send('POST', '/api/goals', body: body);

  Future<void> updateGoal(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/goals/$id', body: body);

  Future<void> deleteGoal(String id, {num? expectedUpdatedAt}) =>
      _deleteSeen('/api/goals/$id', expectedUpdatedAt);

  Future<List<dynamic>> repaymentPlans() => _getList('/api/repayment-plans');

  Future<void> createRepaymentPlan(Map<String, dynamic> body) =>
      _send('POST', '/api/repayment-plans', body: body);

  Future<void> updateRepaymentPlan(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/repayment-plans/$id', body: body);

  Future<void> deleteRepaymentPlan(String id, {num? expectedUpdatedAt}) =>
      _deleteSeen('/api/repayment-plans/$id', expectedUpdatedAt);

  /// 首頁版面跟著登入的人，不跟帳本，所以唯讀帳本也可以存。
  Future<Map<String, dynamic>> saveHomeLayout(Map<String, dynamic> layout) =>
      _getMapFromSend('PUT', '/api/user/settings/home', body: layout);

  /// 收起首頁的一張引導卡，或把它放回來。跟著登入的人，換手機也不會再出現。
  Future<void> putAwayStart(String name, {required bool away}) => _send(
    'PUT',
    '/api/user/settings/start',
    body: {'name': name, 'putAway': away},
  );

  // ── 預算 ────────────────────────────────────────────────────

  Future<List<dynamic>> budgets(String yearMonth) =>
      _getList('/api/budgets?yearMonth=$yearMonth');

  Future<void> createBudget(Map<String, dynamic> body) =>
      _send('POST', '/api/budgets', body: body);

  Future<void> updateBudget(String id, Map<String, dynamic> body) =>
      _send('PUT', '/api/budgets/$id', body: body);

  Future<void> deleteBudget(String id, {num? expectedUpdatedAt}) =>
      _deleteSeen('/api/budgets/$id', expectedUpdatedAt);

  // ── 固定收支 ────────────────────────────────────────────────

  Future<List<dynamic>> recurring() => _getList('/api/recurring');

  Future<void> createRecurring(Map<String, dynamic> body) =>
      _send('POST', '/api/recurring', body: body);

  Future<void> deleteRecurring(String id, {num? expectedUpdatedAt}) =>
      _deleteSeen('/api/recurring/$id', expectedUpdatedAt);

  Future<void> toggleRecurring(String id) =>
      _send('POST', '/api/recurring/$id/toggle');

  /// 看起來每隔一段時間就會有的交易，`{ enabled, suggestions: [...] }`。
  Future<Map<String, dynamic>> recurringSuggestions() =>
      _getMap('/api/recurring/suggestions');

  Future<void> dismissRecurringSuggestion(String signature) => _send(
    'POST',
    '/api/recurring/suggestions/dismiss',
    body: {'signature': signature},
  );

  // ── 股票 ────────────────────────────────────────────────────

  Future<Map<String, dynamic>> stocks() => _getMap('/api/stocks');

  /// 新增股票，回傳 `{ id, market, currency, stockType }`。
  Future<Map<String, dynamic>> createStock(Map<String, dynamic> body) =>
      _getMapFromSend('POST', '/api/stocks', body: body);

  Future<void> deleteStock(String id) => _send('DELETE', '/api/stocks/$id');

  /// 一檔股票的每日股價，只有台股。日期是 `YYYY-MM-DD`，最長五年。
  Future<Map<String, dynamic>> stockHistory(
    String id, {
    required String from,
    required String to,
  }) => _getMap(
    '/api/stocks/${Uri.encodeComponent(id)}/history?from=$from&to=$to',
  );

  /// 目前的報價，回傳 `{ status, name, stockType, currentPrice, dataDate, … }`。
  Future<Map<String, dynamic>> stockQuote({
    required String symbol,
    required String market,
  }) => _getMap(
    '/api/stocks/quote?symbol=${Uri.encodeQueryComponent(symbol)}&market=$market',
  );

  /// 用代號或名稱找台股，回傳 `[{ symbol, name, closingPrice }]`。
  Future<List<dynamic>> searchTwStocks(String query) =>
      _getList('/api/twse/search?q=${Uri.encodeQueryComponent(query)}');

  /// 買賣紀錄，新的在前。給 [stockId] 時只回那一檔。
  Future<List<dynamic>> stockTransactions({String? stockId}) => stockId == null
      ? _getList('/api/stock-transactions')
      : _getList(
          '/api/stock-transactions?stockId=${Uri.encodeQueryComponent(stockId)}',
        );

  /// 記一筆買賣，回傳 `{ id }`。
  Future<Map<String, dynamic>> createStockTransaction(
    Map<String, dynamic> body,
  ) => _getMapFromSend('POST', '/api/stock-transactions', body: body);

  Future<void> deleteStockTransaction(String id) =>
      _send('DELETE', '/api/stock-transactions/$id');

  /// 股利紀錄，新的在前。給 [stockId] 時只回那一檔。
  Future<List<dynamic>> stockDividends({String? stockId}) => stockId == null
      ? _getList('/api/stock-dividends')
      : _getList(
          '/api/stock-dividends?stockId=${Uri.encodeQueryComponent(stockId)}',
        );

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
  Future<Map<String, dynamic>> batchFetchStockPrices([
    List<String>? stockIds,
  ]) => _getMapFromSend(
    'POST',
    '/api/stocks/batch-fetch',
    body: {'stockIds': ?stockIds},
  );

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

  /// 新增定期定額，回傳 `{ id }`。
  Future<Map<String, dynamic>> createStockRecurring(
    Map<String, dynamic> body,
  ) => _getMapFromSend('POST', '/api/stock-recurring', body: body);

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

  /// [date] 所在的那個月或那一週，從星期一開始。[view] 是 `month` 或 `week`。
  Future<Map<String, dynamic>> calendar({
    required String date,
    required String view,
  }) => _getMap('/api/calendar?date=$date&view=$view&weekStart=monday');

  // ── 匯率 ────────────────────────────────────────────────────

  /// `{ rates: [{ currency, rateToTwd }], settings: { autoUpdate, lastSyncedAt,
  /// sharedLedger } }`。
  Future<Map<String, dynamic>> exchangeRateBook() =>
      _getMap('/api/exchange-rates');

  /// 只改一種幣別，其他的不動。
  Future<void> setExchangeRate(String currency, num rateToTwd) => _send(
    'PUT',
    '/api/exchange-rates/${Uri.encodeComponent(currency)}',
    body: {'rateToTwd': rateToTwd},
  );

  Future<void> deleteExchangeRate(String currency) =>
      _send('DELETE', '/api/exchange-rates/${Uri.encodeComponent(currency)}');

  Future<void> setExchangeRateAutoUpdate(bool on) =>
      _send('PUT', '/api/exchange-rates/settings', body: {'autoUpdate': on});

  /// 立即抓最新匯率。回傳和 [exchangeRateBook] 相同，另外有 `message`。
  Future<Map<String, dynamic>> refreshExchangeRates(List<String> currencies) =>
      _getMapFromSend(
        'POST',
        '/api/exchange-rates/refresh',
        body: {'currencies': currencies},
      );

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

  /// 記一筆股利，回傳 `{ id }`。
  Future<Map<String, dynamic>> createStockDividend(Map<String, dynamic> body) =>
      _getMapFromSend('POST', '/api/stock-dividends', body: body);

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

  /// 記帳時建議分類、找出可能是固定收支的帳。
  Future<Map<String, dynamic>> smartAssist() =>
      _getMap('/api/user/settings/smart-assist');

  Future<void> setSmartAssist(bool enabled) => _send(
    'PUT',
    '/api/user/settings/smart-assist',
    body: {'enabled': enabled},
  );

  /// 完整的使用者資料，比 [me] 多了 `timezone`。
  Future<Map<String, dynamic>> userProfile() => _getMap('/api/users/me');

  Future<void> setTimezone(String timezone) => _send(
    'PATCH',
    '/api/users/me/timezone',
    body: {'timezone': timezone, 'source': 'manual'},
  );

  // ── 帳號安全 ────────────────────────────────────────────────
  /// 復原碼還剩幾組，不含內容：`{ generated, remaining, total, createdAt }`。
  Future<Map<String, dynamic>> recoveryCodes() =>
      _getMap('/api/account/recovery-codes');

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
    final login = _loginCount, signedIn = isLoggedIn;
    final rows = await _send('GET', '/api/ledgers');
    if (rows is! List) throw const FormatException('Invalid ledger list');
    updateLedgerRoleState(rows);
    // 等的時候登出或換人登入，這份清單就不是現在這個人的。
    if (login == _loginCount && isLoggedIn == signedIn) {
      _ledgerRows.value = rows;
      if (signedIn && rows.isNotEmpty) {
        _knownLedgers.value = {
          for (final row in rows.whereType<Map>())
            '${row['id'] ?? ''}': (
              name: '${row['name'] ?? ''}',
              readOnly: row['role'] == 'viewer',
            ),
        };
      }
    }
    return rows;
  }

  /// 這次登入以來最近一次讀到的帳本，用識別碼查。還沒讀到時是 null，
  /// 這時不能說哪一本已經不在了。
  ValueListenable<Map<String, KnownLedger>?> get knownLedgers => _knownLedgers;
  final _knownLedgers = ValueNotifier<Map<String, KnownLedger>?>(null);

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

  /// 向伺服器確認 [ledgerId] 是不是唯讀。等的時候可能換了帳本，所以看的是指定的那本，
  /// 不是目前選的。問不到時，還在同一本就用已經知道的，不然交給伺服器把關。
  Future<bool> isLedgerReadOnly(String ledgerId) async {
    if (isPersonalLedgerId(ledgerId)) return false;
    try {
      return _roleOf(ledgerId, await ledgers()) == 'viewer';
    } catch (_) {
      return ledgerId == _activeLedgerId && activeLedgerReadOnly;
    }
  }

  static String _roleOf(String ledgerId, List<dynamic> rows) =>
      '${rows.whereType<Map>().where((row) => '${row['id'] ?? ''}' == ledgerId).firstOrNull?['role'] ?? ''}';

  /// 依帳本清單更新目前帳本的唯讀狀態；選取的帳本已不在清單中時視為
  /// 個人帳本（可寫），避免殘留的 viewer 狀態永久鎖住寫入。
  void updateLedgerRoleState(List<dynamic> rows) {
    final active = _activeLedgerId;
    if (active.isEmpty) {
      _activeLedgerReadOnly.value = false;
      return;
    }
    _activeLedgerReadOnly.value = _roleOf(active, rows) == 'viewer';
  }

  /// 建立空白共享帳本。
  Future<Map<String, dynamic>> createLedger(String name) =>
      _getMapFromSend('POST', '/api/ledgers', body: {'name': name});

  /// 別人寄給我、還沒回覆的邀請，以及最近加入我的帳本的人。畫面用 [LedgerInvites]，
  /// 不要各自讀。
  Future<Map<String, dynamic>> receivedLedgerInvitations() =>
      _getMap('/api/ledgers/invitations');

  /// 連結裡的邀請還能不能用、要用哪個信箱登入。還沒登入也能問，那時只說這兩件事。
  Future<Map<String, dynamic>> previewLedgerInvitation(String token) =>
      _getMapFromSend(
        'POST',
        '/api/ledgers/invitations/preview',
        body: {'token': token},
      );

  /// 加入帳本，已經加入時再送一次也會成功。[which] 是清單裡的 `invitationId`，
  /// 或信裡連結的 `token`。
  Future<Map<String, dynamic>> acceptLedgerInvitation(
    Map<String, String> which,
  ) => _getMapFromSend('POST', '/api/ledgers/invitations/accept', body: which);

  /// 拒絕邀請，之後連結也不能用了。
  Future<void> declineLedgerInvitation(Map<String, String> which) =>
      _send('POST', '/api/ledgers/invitations/decline', body: which);

  /// 帳本成員清單。
  Future<Map<String, dynamic>> ledgerMembers(String ledgerId) =>
      _getMap('/api/ledgers/${Uri.encodeComponent(ledgerId)}/members');

  String _ledgerPath(String id, [String rest = '']) =>
      '/api/ledgers/${Uri.encodeComponent(id)}$rest';

  /// 改名，只有擁有者可以。舊的伺服器沒有這個路徑。
  Future<void> renameLedger(String id, String name) =>
      _send('PATCH', _ledgerPath(id), body: {'name': name});

  /// 永久刪除，只有擁有者可以。每一次都要五分鐘內登入過，舊的伺服器沒有這個路徑。
  Future<void> deleteLedger(String id, String confirmName) =>
      _send('DELETE', _ledgerPath(id), body: {'confirmName': confirmName});

  /// 寄邀請信。[role] 是 `editor` 或 `viewer`。寄信可能要等一陣子。
  /// 信寄不出去時邀請還在，回應的 `mailed` 是 false。
  Future<Map<String, dynamic>> inviteLedgerMember(
    String id,
    String email,
    String role,
  ) => _getMapFromSend(
    'POST',
    _ledgerPath(id, '/members'),
    body: {'email': email, 'role': role},
    timeout: const Duration(seconds: 60),
  );

  Future<void> setLedgerMemberRole(String id, String userId, String role) =>
      _send(
        'PATCH',
        _ledgerPath(id, '/members'),
        body: {'userId': userId, 'role': role},
      );

  Future<void> removeLedgerMember(String id, String userId) =>
      _send('DELETE', _ledgerPath(id, '/members'), body: {'userId': userId});

  Future<void> transferLedger(String id, String userId) =>
      _send('POST', _ledgerPath(id, '/transfer'), body: {'userId': userId});

  /// 寄出去、對方還沒加入的邀請，包含最近 30 天過期和被拒絕的。
  Future<List<dynamic>> ledgerInvitations(String id) =>
      _getList(_ledgerPath(id, '/invitations?all=1'));

  Future<void> revokeLedgerInvitation(String id, String invitationId) => _send(
    'DELETE',
    _ledgerPath(id, '/invitations'),
    body: {'invitationId': invitationId},
  );

  /// 誰做了什麼，只有擁有者看得到。
  Future<List<dynamic>> ledgerAudit(String id) =>
      _getList(_ledgerPath(id, '/audit?limit=50'));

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

  /// 立刻寄一封（僅管理員）。回傳 `{ status, sent, failed, skipped, reason }`；
  /// 寄信可能要等一陣子。
  Future<Map<String, dynamic>> runReportSchedule(String id) => _getMapFromSend(
    'POST',
    '/api/admin/report-schedules/$id/run-now',
    timeout: const Duration(seconds: 60),
  );

  // ── 手機通知 ────────────────────────────────────────────────
  /// 這個網站能不能通知這支手機：`{ android, ios, firebase, registered }`。
  Future<Map<String, dynamic>> pushDevice() => _getMap('/api/push/device');

  Future<void> registerPushDevice(String platform, String token) => _send(
    'PUT',
    '/api/push/device',
    body: {'platform': platform, 'token': token},
  );

  Future<void> removePushDevice() => _send('DELETE', '/api/push/device');

  /// 傳一則測試通知到這支手機。
  Future<void> testPushDevice() => _send(
    'POST',
    '/api/push/device/test',
    timeout: const Duration(seconds: 30),
  );

  /// 要通知哪些：`bill_due`、`budget_exceeded`、`dividend`、`ledger`。和網頁共用。
  Future<Map<String, bool>> pushPreferences() async =>
      _pushKinds(await _getMap('/api/push/preferences'));

  Future<Map<String, bool>> setPushPreference(String kind, bool on) async =>
      _pushKinds(
        await _getMapFromSend('PUT', '/api/push/preferences', body: {kind: on}),
      );

  static Map<String, bool> _pushKinds(Map<String, dynamic> body) => {
    for (final entry in (body['preferences'] as Map? ?? const {}).entries)
      '${entry.key}': entry.value == true,
  };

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

  /// 刪除使用者（僅超級管理員）。有照片沒刪乾淨時回傳 `warning`。
  /// 照片要一起清掉，多的時候比較久。
  Future<Map<String, dynamic>> adminDeleteUser(String id) => _getMapFromSend(
    'DELETE',
    '/api/admin/users/${Uri.encodeComponent(id)}',
    timeout: _long,
  );

  // ── 管理員：登入稽核 ────────────────────────────────────────
  /// 管理員登入稽核（僅管理員）。回傳 `{ logs: [...] }`。
  Future<List<dynamic>> adminLoginAudit() async {
    final r = await _send('GET', '/api/admin/login-audit?scope=all');
    return r is Map && r['logs'] is List ? r['logs'] as List : [];
  }

  /// 後台首頁要看的狀態，只能讀。[path] 是 `/api/admin/` 之後的部分或完整路徑。
  Future<dynamic> adminStatus(String path) =>
      _send('GET', path.startsWith('/') ? path : '/api/admin/$path');

  // ── 管理員：維運動作 ────────────────────────────────────────
  /// 照片和股價可能要做好幾分鐘，太早放棄會看不到結果。
  static const _long = Duration(minutes: 10);

  /// 立即觸發一次股價更新（略過交易時段閘門，僅管理員）。
  Future<Map<String, dynamic>> adminRunStockPriceUpdate() => _getMapFromSend(
    'POST',
    '/api/admin/stock-price-update/run-now',
    timeout: _long,
  );

  /// 重新壓縮 S3 交易照片（僅管理員）。
  Future<Map<String, dynamic>> adminCompressTransactionPhotos() =>
      _getMapFromSend(
        'POST',
        '/api/admin/transaction-photos/compress',
        timeout: _long,
      );

  /// 批次加密既有明文交易照片（僅管理員）。
  Future<Map<String, dynamic>> adminEncryptTransactionPhotos() =>
      _getMapFromSend(
        'POST',
        '/api/admin/transaction-photos/encrypt',
        timeout: _long,
      );

  /// 伺服器時間快照（僅管理員）。
  Future<Map<String, dynamic>> adminServerTime() =>
      _getMap('/api/admin/server-time');

  /// NTP 同步伺服器時間（僅管理員）。
  Future<Map<String, dynamic>> adminNtpSync() =>
      _getMapFromSend('POST', '/api/admin/server-time/ntp-sync');

  /// 清除上次和標準時間比對的結果。
  Future<void> adminResetTimeOffset() =>
      _send('PUT', '/api/admin/server-time', body: {'mode': 'reset'});
}
