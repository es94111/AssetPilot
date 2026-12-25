import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show
        ButtonStyleButton,
        IconButton,
        InkWell,
        MaterialButton,
        PopupMenuButton,
        PopupMenuItem;
import 'package:sentry_flutter/sentry_flutter.dart';

/// assetpilot-app 專案的 Sentry DSN。
///
/// 對行動 App 來說 DSN 不算機密（無論如何都會被打包進 binary），因此可直接內嵌。
/// 若日後要指向不同的 Sentry 專案，可在建置時覆寫：
///   flutter build appbundle --dart-define=SENTRY_DSN=https://...
const String sentryDsn = String.fromEnvironment(
  'SENTRY_DSN',
  defaultValue: 'https://23869632046d947149cd51a80aef46ce@o4511575169040384.ingest.de.sentry.io/4511578714931280',
);

/// 設定 Sentry SDK。在 `main.dart` 透過 `SentryFlutter.init` 套用。
void configureSentry(SentryFlutterOptions options) {
  options.dsn = sentryDsn;
  // 用建置模式區分環境，方便在 Sentry 後台過濾 production / 開發中事件。
  options.environment = kReleaseMode ? 'production' : 'development';
  // 效能追蹤取樣率：先用 20%，事件量大時可再調低（純錯誤監控可設為 0）。
  options.tracesSampleRate = 0.2;
  // 財務 App：絕不附帶可識別個資（IP、Cookie、預設 request body 等）。
  options.sendDefaultPii = false;
  // API client 已把 HTTP 失敗轉為可重試的 ApiException，並另以不含個資的結構化
  // log 記錄 path／status／例外型別。關閉 SentryHttpClient 的重複 error event，
  // 仍保留 HTTP performance spans 與 breadcrumbs。
  options.captureFailedRequests = false;
  // 原生當機、Android ANR 與 iOS App Hang 屬診斷資料，維持啟用；
  // 截圖與畫面階層可能挾帶金額、帳號或備註，財務 App 明確不收集。
  // User Feedback 亦不啟用，避免使用者在回饋表單誤填財務或登入資料。
  options.enableNativeCrashHandling = true;
  options.anrEnabled = true;
  options.enableAppHangTracking = true;
  options.attachScreenshot = false;
  options.attachViewHierarchy = false;
  // 結構化日誌（Sentry Logs）與指標（Sentry Metrics）自 SDK 10 起恆常啟用，
  // 無需（也沒有）啟用旗標；可用 `Sentry.logger` 送出 info/warn/error 等級日誌、
  // 以 `Sentry.metrics.count/gauge/distribution(...)` 發送指標。
  // 注意：寫 log／指標時不要帶入金額、Cookie、JWT 等機敏內容。

  // Session Replay（畫面回溯錄製）。本 App 為財務性質，採最保守策略：
  //   - 正式版（release）：平時完全不錄一般 session，只有發生錯誤/當機時才回溯
  //     錄一段（onErrorSampleRate=1.0），把畫面錄製的隱私衝擊降到最低。
  //   - 開發版（debug）：全程錄製，方便驗證設定。
  options.replay.sessionSampleRate = kReleaseMode ? 0.0 : 1.0;
  options.replay.onErrorSampleRate = 1.0;

  // 遮罩策略：使用者的內容一律打碼，App 自身的介面圖案保留可見以便辨識畫面。
  //   - maskAllText：所有文字（含金額、帳號、Email）全程打碼。
  //   - maskAllImages：使用者內容圖片（交易憑證照片，以 Image.network /
  //     Image.file 載入）全程打碼。
  //   - maskAssetImages=false：App 打包在程式內的 asset 圖片（品牌 logo、插圖等）
  //     非使用者資料，不打碼（此為套件預設，這裡明確標示意圖）。
  //   - unmask<Icon>()：Flutter 的 Icon 內部以 RichText 渲染，會被 maskAllText
  //     的 RichText 規則一併打碼，導致 App 自己的圖示（錢包、導覽列等）在回溯中
  //     被黑掉。這裡明確解除遮罩讓 App 圖示可見；Icon 為固定字型字符、不含任何
  //     使用者或財務資料，解除遮罩無隱私風險。
  //   （本專案 release 只用 --split-debug-info 上傳 Dart symbols，不開
  //   --obfuscate；型別名稱保留，泛型遮罩規則可靠生效。若日後啟用
  //   obfuscate，必須先以正式版 Replay 實測遮罩規則再上線。）
  options.privacy.maskAllText = true;
  options.privacy.maskAllImages = true;
  options.privacy.maskAssetImages = false;
  // ignore: experimental_member_use
  options.privacy.unmask<Icon>();

  // 送出前再保險清掉可能挾帶的機敏標頭（JWT Cookie、Authorization）與查詢字串。
  options.beforeSend = _scrubSensitiveData;

  // HTTP 自動埋點（api_client 以 SentryHttpClient 發送）會為每個 API 請求產生
  // 效能 span 與麵包屑，用來監控 API 延遲造成的效能下降。但 SDK 預設會把請求的
  // query string（如搜尋 `?keyword=…`）一併記進 span 與麵包屑；本 App 為財務性質，
  // 與 _logPath() 對 Sentry Logs 的處理一致，於送出前一律移除 http.query／
  // http.fragment，只保留路徑、方法、狀態碼與耗時（效能診斷所需、非個資）。
  options.beforeBreadcrumb = _scrubHttpBreadcrumb;
  options.beforeSendTransaction = _scrubHttpSpans;

  _trackMaterialUiTaps(options);
}

/// 讓點擊麵包屑與 UI 互動追蹤認得 `material_ui`／`cupertino_ui` 的按鈕。
///
/// SentryWidget 內建只比對 `package:flutter/material.dart` 與
/// `package:flutter/cupertino.dart` 的型別；App 改用拆出來的套件後，同名按鈕
/// 是不同的類別，不登記就不會留下點擊紀錄。名稱與是否啟用的判斷沿用 SDK
/// 內建規則；sendDefaultPii 關閉，所以不會讀取按鈕上的文字。
void _trackMaterialUiTaps(SentryFlutterOptions options) {
  options
    ..addUserInteractionWidget<ButtonStyleButton>(
      'ButtonStyleButton',
      isEnabled: (widget) => widget.enabled,
    )
    ..addUserInteractionWidget<MaterialButton>(
      'MaterialButton',
      isEnabled: (widget) => widget.enabled,
    )
    ..addUserInteractionWidget<CupertinoButton>(
      'CupertinoButton',
      isEnabled: (widget) => widget.enabled,
    )
    ..addUserInteractionWidget<InkWell>(
      'InkWell',
      isEnabled: (widget) => widget.onTap != null,
    )
    ..addUserInteractionWidget<IconButton>(
      'IconButton',
      isEnabled: (widget) => widget.onPressed != null,
    )
    ..addUserInteractionWidget<PopupMenuButton<Object?>>(
      'PopupMenuButton',
      isEnabled: (widget) => widget.enabled,
    )
    ..addUserInteractionWidget<PopupMenuItem<Object?>>(
      'PopupMenuItem',
      isEnabled: (widget) => widget.enabled,
    );
}

/// 移除事件中可能挾帶 JWT Cookie / 授權資訊的標頭，避免上傳到 Sentry。
///
/// App 以 `flutter_secure_storage` 保管登入 Cookie、並會處理金額與記帳憑證照片，
/// 這些都不應離開裝置進到第三方監控服務。
FutureOr<SentryEvent?> _scrubSensitiveData(SentryEvent event, Hint hint) {
  if (_isTransientHandshakeFailure(event)) return null;

  final request = event.request;
  if (request != null) {
    // 只保留診斷需要的欄位。網址路徑、Cookie、帳本標頭與請求本文都可能含個資。
    event.request = SentryRequest(method: request.method);
  }
  return event;
}

/// 丟棄行動網路或 TLS 瞬斷造成的暫時性握手失敗。
///
/// API client 已會把這類錯誤轉成使用者可讀的連線失敗訊息；若再由
/// SentryHttpClient 自動上報，會形成無法從程式碼修復的單次連線雜訊。
bool _isTransientHandshakeFailure(SentryEvent event) {
  final exceptions = event.exceptions;
  if (exceptions == null) return false;
  return exceptions.any((exception) {
    final type = exception.type ?? '';
    final value = exception.value ?? '';
    return type == 'HandshakeException' &&
        value.contains('Connection terminated during handshake');
  });
}

/// HTTP 診斷只記錄方法、狀態和耗時，避免 URL 的路徑攜帶帳本或交易編號。
Breadcrumb? _scrubHttpBreadcrumb(Breadcrumb? breadcrumb, Hint hint) {
  if (breadcrumb != null && breadcrumb.category == 'http') {
    breadcrumb.message = null;
    breadcrumb.data = {
      for (final entry
          in breadcrumb.data?.entries ?? const <MapEntry<String, dynamic>>[])
        if (const {
          'method',
          'status_code',
          'duration',
          'duration_ms',
        }.contains(entry.key))
          entry.key: entry.value,
    };
  }
  return breadcrumb;
}

/// 移除效能交易中各 HTTP span 的查詢字串與片段。span 結束後 removeData 會被忽略，
/// 故直接操作 data map（getter 回傳的是即時參照）移除機敏鍵。
FutureOr<SentryTransaction?> _scrubHttpSpans(
  SentryTransaction transaction,
  Hint hint,
) {
  for (final span in transaction.spans) {
    if (span.context.operation.startsWith('http')) {
      span.context.description = 'HTTP';
      span.data.removeWhere(
        (key, _) =>
            key.startsWith('url.') ||
            key == 'url' ||
            key == 'http.url' ||
            key == 'http.target' ||
            key == 'http.route',
      );
    }
    span.data
      ..remove('http.query')
      ..remove('http.fragment');
  }
  return transaction;
}
