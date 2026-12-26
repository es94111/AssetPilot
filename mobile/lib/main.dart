import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'api_client.dart';
import 'app.dart';
import 'l10n.dart';
import 'platform/exchange_folder.dart';
import 'sentry_config.dart';
import 'ui/platform.dart';
import 'ui/preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 打包時只留下用到的圖示；沒有這一行，六種線寬的整包字型都會放進 App。
  LucideIcons.forceCompileTimeTreeShaking();

  // Android 15（targetSdk 35）起，系統強制以 edge-to-edge 顯示，且
  // Window.setStatusBarColor／setNavigationBarColor 等系統列著色 API 已棄用並失效。
  // 啟用 edge-to-edge，系統列外觀隨 App 主題更新；Scaffold 與 SafeArea 處理安全區內距。
  // 參考：https://developer.android.com/about/versions/15/behavior-changes-15#edge-to-edge
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // 用 SentryFlutter.init 包住整個啟動流程，連初始化階段的錯誤也能被攔截上報。
  await SentryFlutter.init(
    configureSentry,
    appRunner: () async {
      await clearLegacyAppLocale();
      await loadThemeMode();
      await loadUiPreferences();
      await ApTransparency.refresh();
      await ApiClient.instance.init();
      unawaited(ExchangeFolder.sweep());
      // SentryWidget 是 Session Replay 擷取畫面所需的根節點包裝。
      runApp(SentryWidget(child: const AssetPilotApp()));
    },
  );
}
