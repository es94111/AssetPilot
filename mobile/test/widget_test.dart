import 'package:assetpilot/app.dart';
import 'package:shared_preferences/shared_preferences.dart';
// AssetPilot 安卓客戶端的基本 widget 測試。

import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/brand.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/admin_screen.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/screens/stocks_screen.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/sentry_config.dart';
import 'package:assetpilot/format.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/widgets.dart';

double _contrastRatio(Color foreground, Color background) {
  final foregroundLuma = foreground.computeLuminance() + .05;
  final backgroundLuma = background.computeLuminance() + .05;
  return foregroundLuma > backgroundLuma
      ? foregroundLuma / backgroundLuma
      : backgroundLuma / foregroundLuma;
}

void main() {
  test('帳本選取標頭只套用於共用記帳與投資資料 API', () {
    for (final path in [
      '/api/accounts',
      '/api/transactions/tx-1',
      '/api/stocks',
      '/api/stock-transactions',
      '/api/stock-dividends',
      '/api/stock-recurring',
      '/api/exchange-rates/TWD',
    ]) {
      expect(ApiClient.isLedgerDataPath(path), isTrue, reason: path);
    }
    for (final path in [
      '/api/user/settings',
      '/api/user/report-schedules',
      '/api/user/api-tokens',
      '/api/stocks-other',
    ]) {
      expect(ApiClient.isLedgerDataPath(path), isFalse, reason: path);
    }
  });

  test('Sentry 保留 HTTP 診斷但不重複建立已處理的失敗事件', () {
    final options = SentryFlutterOptions();

    configureSentry(options);

    expect(options.captureFailedRequests, isFalse);
    expect(options.recordHttpBreadcrumbs, isTrue);
    expect(options.tracesSampleRate, 0.2);
    expect(options.sendDefaultPii, isFalse);
    expect(options.enableNativeCrashHandling, isTrue);
    expect(options.anrEnabled, isTrue);
    expect(options.enableAppHangTracking, isTrue);
    expect(options.attachScreenshot, isFalse);
    expect(options.attachViewHierarchy, isFalse);
    expect(options.privacy.maskAllText, isTrue);
    expect(options.privacy.maskAllImages, isTrue);
    expect(options.privacy.maskAssetImages, isFalse);
  });

  test('Sentry 點擊紀錄認得 material_ui／cupertino_ui 的按鈕', () {
    final options = SentryFlutterOptions();

    configureSentry(options);

    // userInteractionWidgetTypes 是 SDK 內部欄位，這裡只用來確認登記結果。
    String? nameOf(Widget widget) =>
        // ignore: invalid_use_of_internal_member
        options.userInteractionWidgetTypes.nameOf(widget);
    void tap() {}
    const label = Text('x');

    expect(
      nameOf(ElevatedButton(onPressed: tap, child: label)),
      'ButtonStyleButton',
    );
    expect(
      nameOf(MaterialButton(onPressed: tap, child: label)),
      'MaterialButton',
    );
    expect(
      nameOf(CupertinoButton(onPressed: tap, child: label)),
      'CupertinoButton',
    );
    expect(nameOf(InkWell(onTap: tap, child: label)), 'InkWell');
    expect(
      nameOf(IconButton(onPressed: tap, icon: const Icon(Icons.add))),
      'IconButton',
    );
    expect(
      nameOf(PopupMenuButton<String>(itemBuilder: (_) => const [])),
      'PopupMenuButton',
    );
    expect(
      nameOf(const PopupMenuItem<int>(value: 1, child: label)),
      'PopupMenuItem',
    );

    // 停用的按鈕不留點擊紀錄，與 SDK 內建規則一致。
    expect(nameOf(const ElevatedButton(onPressed: null, child: label)), isNull);
    expect(nameOf(const InkWell(child: label)), isNull);
    expect(
      nameOf(const IconButton(onPressed: null, icon: Icon(Icons.add))),
      isNull,
    );
    expect(nameOf(const Text('plain')), isNull);
  });

  test('只有首次可安全重放的 GET 暫時性狀態碼會重試', () {
    for (final statusCode in [502, 503, 504, 521]) {
      expect(
        ApiClient.shouldRetryTransientGetStatus(
          'GET',
          '/api/config',
          statusCode,
          0,
        ),
        isTrue,
      );
    }

    expect(
      ApiClient.shouldRetryTransientGetStatus('GET', '/api/config', 500, 0),
      isFalse,
    );
    expect(
      ApiClient.shouldRetryTransientGetStatus('GET', '/api/config', 400, 0),
      isFalse,
    );
    expect(
      ApiClient.shouldRetryTransientGetStatus('POST', '/api/config', 503, 0),
      isFalse,
    );
    expect(
      ApiClient.shouldRetryTransientGetStatus('GET', '/api/config', 503, 1),
      isFalse,
    );
    expect(
      ApiClient.shouldRetryTransientGetStatus(
        'GET',
        '/api/auth/google/state',
        503,
        0,
      ),
      isFalse,
    );
  });

  test('GET 重試暫時性傳輸例外，但排除寫入與一次性 challenge', () {
    final clientException = http.ClientException('connection aborted');

    expect(
      ApiClient.shouldRetryTransientGetException(
        'GET',
        '/api/config',
        clientException,
        0,
      ),
      isTrue,
    );
    expect(
      ApiClient.shouldRetryTransientGetException(
        'GET',
        '/api/config',
        TimeoutException('timed out'),
        0,
      ),
      isTrue,
    );
    expect(
      ApiClient.shouldRetryTransientGetException(
        'POST',
        '/api/config',
        clientException,
        0,
      ),
      isFalse,
    );
    expect(
      ApiClient.shouldRetryTransientGetException(
        'GET',
        '/api/config',
        clientException,
        1,
      ),
      isFalse,
    );
    expect(
      ApiClient.shouldRetryTransientGetException(
        'GET',
        '/api/app/integrity/nonce',
        clientException,
        0,
      ),
      isFalse,
    );
    expect(
      ApiClient.shouldRetryTransientGetException(
        'GET',
        '/api/auth/google/state?flow=login',
        clientException,
        0,
      ),
      isFalse,
    );
  });

  test('介面與格式固定使用臺灣繁體中文', () {
    expect(appLocale.toLanguageTag(), 'zh-Hant-TW');
    expect(appIntlLocaleTag, 'zh_TW');
    expect(trKey('authLoginButton'), '登入');
  });

  test('金融格式保留正負方向且主題提供語義顏色', () {
    expect(signed(1234), '+1,234');
    expect(signed(-1234), '−1,234');
    expect(signed(0), '0');

    final light = assetPilotThemeFor(Brightness.light);
    final dark = assetPilotThemeFor(Brightness.dark);
    expect(light.income, isNot(dark.income));
    expect(light.profit, isNot(light.loss));

    // 與網站配色風格一致的語意色、圓角和字體。
    expect(light.income, const Color(0xFF1F6F54));
    expect(light.expense, const Color(0xFFBD3B4B));
    expect(light.net, const Color(0xFF8C581A));
    expect(dark.income, const Color(0xFF7DD3AE));
    expect(dark.expense, const Color(0xFFF2949E));
    expect(dark.net, const Color(0xFFEAB86E));
    expect(light.chartPalette.first, const Color(0xFFBD3F60));
    expect(dark.chartPalette.first, const Color(0xFFF09AB0));
    expect(light.chartPalette.length, dark.chartPalette.length);
    expect(
      [ApRadius.sm, ApRadius.md, ApRadius.lg, ApRadius.xl],
      [8, 12, 16, 20],
    );

    for (final brightness in Brightness.values) {
      final theme = buildAssetPilotTheme(brightness);
      final button = theme.filledButtonTheme.style!;
      final systemBars = theme.appBarTheme.systemOverlayStyle!;
      expect(systemBars.statusBarColor, Colors.transparent);
      expect(systemBars.statusBarBrightness, brightness);
      final iconBrightness = brightness == Brightness.light
          ? Brightness.dark
          : Brightness.light;
      expect(systemBars.statusBarIconBrightness, iconBrightness);
      expect(systemBars.systemNavigationBarIconBrightness, iconBrightness);
      expect(theme.textTheme.titleLarge?.fontFamily, 'Nunito');
      expect(
        theme.textTheme.titleLarge?.fontFamilyFallback,
        contains('Noto Sans TC'),
      );
      expect(theme.textTheme.bodyMedium?.fontFamily, 'Nunito');
      expect(button.shape?.resolve({}), isA<RoundedRectangleBorder>());
      expect(button.backgroundColor?.resolve({}), const Color(0xFFB83D5D));
      expect(button.foregroundColor?.resolve({}), Colors.white);

      for (final slice in apTokensFor(brightness).chartPalette) {
        final ratio = _contrastRatio(apChartLabelColor(slice), slice);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: 'Chart slice $slice');
      }
    }
  });

  test('預算越接近上限，提醒越強，超過才算超出', () {
    Budget budget(num used, [num amount = 6000]) => Budget(
      id: 'b',
      categoryId: 'food',
      yearMonth: '2026-12',
      amount: amount,
      used: used,
    );
    expect(budget(4200).status, BudgetStatus.ok); // 70%
    expect(budget(4799).status, BudgetStatus.ok);
    expect(budget(4800).status, BudgetStatus.near); // 80%
    expect(budget(5700).status, BudgetStatus.near);
    expect(budget(6000).status, BudgetStatus.near); // 剛好用完不算超出
    expect(budget(6001).status, BudgetStatus.over);
    expect(budget(50, 0).status, BudgetStatus.over);
    expect(budget(0, 0).status, BudgetStatus.ok);
    // 超出一點點也不能寫成 100%，剛好 110% 不能多出 1%。
    expect(budget(6010).percent, 101);
    expect(budget(6600).percent, 110);
    expect(budget(4799).percent, 80);
  });

  test('臺幣明細與摘要共用負號、幣別和千分位', () {
    expect(money(-1260, ' TWD '), '-NT\$ 1,260');
    expect(money(1260, 'twd'), twd(1260));
    expect(money(26.5, 'USD'), contains('26.50'));
    // 台股的每股價格有小數，不能取整數。
    expect(sharePrice(68.4, 'TWD'), 'NT\$ 68.40');
    expect(sharePrice(1465, 'TWD'), 'NT\$ 1,465');
    expect(sharePrice(271.3, 'USD'), money(271.3, 'USD'));
  });

  testWidgets('外幣支出先顯示臺幣金額，再顯示有負號的原幣', (tester) async {
    final transaction = Txn.fromJson({
      'id': 'foreign-expense',
      'type': 'expense',
      'amount': 405,
      'originalAmount': 12.5,
      'currency': 'USD',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TransactionAmount(transaction, color: Colors.red)),
      ),
    );
    expect(find.text('-NT\$ 405'), findsOneWidget);
    expect(find.text('-USD 12.50'), findsOneWidget);

    final legacy = Txn.fromJson({
      'id': 'legacy-foreign-expense',
      'type': 'expense',
      'amount': 217,
      'original_amount': 0,
      'originalAmount': 217,
      'currency': 'USD',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TransactionAmount(legacy, color: Colors.red)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('-NT\$ 217'), findsOneWidget);
    expect(find.textContaining('USD'), findsNothing);
  });

  testWidgets('唯讀管理員可查看設定及使用者，寫入控制不會出現', (tester) async {
    final requestedMethods = <String>[];
    ApiClient.testClientFactory = () => MockClient((request) async {
      requestedMethods.add(request.method);
      final response = switch (request.url.path) {
        '/api/admin/system-settings' => {'publicRegistration': true},
        '/api/admin/users' => [
          {'id': 'fixture', 'displayName': '合成一般使用者'},
        ],
        '/api/admin/login-audit' => {'logs': []},
        _ => throw StateError('Unexpected path ${request.url.path}'),
      };
      return http.Response(
        jsonEncode(response),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    addTearDown(() => ApiClient.testClientFactory = null);

    await tester.pumpWidget(
      MaterialApp(home: const AdminScreen(canWrite: false)),
    );
    await tester.pumpAndSettle();
    expect(find.text(trKey('adminReadOnlyNotice')), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(find.byType(SwitchListTile).first)
          .onChanged,
      isNull,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).first).readOnly,
      isTrue,
    );
    expect(find.text(trKey('commonSave')), findsNothing);

    await tester.tap(find.text(trKey('adminUsersTitle')));
    await tester.pumpAndSettle();
    expect(find.text('合成一般使用者'), findsOneWidget);
    expect(find.byTooltip(trKey('adminDeleteUser')), findsNothing);
    expect(find.byTooltip(trKey('adminMakeAdmin')), findsNothing);
    expect(requestedMethods, isNotEmpty);
    expect(requestedMethods, everyElement('GET'));
  });

  testWidgets('帳戶與持股的摘要在深淺色主題都有足夠對比', (tester) async {
    ApiClient.testClientFactory = () => MockClient((request) async {
      final response = switch (request.url.path) {
        '/api/accounts' => [
          {'id': 'bank', 'name': '測試帳戶', 'twdAccumulated': 10000},
        ],
        '/api/stocks' => {
          'portfolioSummary': {
            'totalMarketValue': 20000,
            'totalPL': -1234,
            'totalReturnRate': -5.81,
          },
        },
        _ => throw StateError('Unexpected path ${request.url.path}'),
      };
      return http.Response(
        jsonEncode(response),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    addTearDown(() => ApiClient.testClientFactory = null);

    final scenarios = [
      (
        const AccountsScreen(),
        [trKey('mobileLegacyTotalAssetsInTwd'), twd(10000)],
      ),
      (
        const StocksScreen(),
        [trKey('mobileLegacyMarketValue'), twd(20000), signed(-1234), '-5.81%'],
      ),
    ];
    for (final brightness in Brightness.values) {
      final theme = buildAssetPilotTheme(brightness);
      for (final (screen, labels) in scenarios) {
        await tester.pumpWidget(MaterialApp(theme: theme, home: screen));
        await tester.pumpAndSettle();

        for (final label in labels) {
          final textFinder = find.text(label);
          final text = tester.widget<Text>(textFinder);
          final card = tester.widget<LedgerCard>(
            find.ancestor(of: textFinder, matching: find.byType(LedgerCard)),
          );
          expect(card.gradient, isNull);
          expect(
            _contrastRatio(
              text.style!.color!,
              card.color ?? theme.colorScheme.surface,
            ),
            greaterThanOrEqualTo(4.5),
            reason: '$brightness $label',
          );
        }
      }
    }
  });

  testWidgets('所有網頁共用圖示都能由 Flutter 解碼', (tester) async {
    await tester.runAsync(() async {
      for (final icon in ApIconName.values) {
        final picture = await vg.loadPicture(
          SvgAssetLoader(icon.assetPath),
          null,
        );
        expect(picture.size.isEmpty, isFalse, reason: icon.name);
        picture.picture.dispose();
      }
    });
  });

  testWidgets('從英文裝置語系與舊語系偏好啟動時仍顯示繁體中文', (tester) async {
    SharedPreferences.setMockInitialValues({'appLocale': 'en'});
    await clearLegacyAppLocale();
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.containsKey('appLocale'), isFalse);
    final platform = tester.binding.platformDispatcher;
    platform.localesTestValue = const [Locale('en', 'US')];
    addTearDown(platform.clearLocalesTestValue);

    await tester.pumpWidget(const AssetPilotApp());
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.locale?.toLanguageTag(), 'zh-Hant-TW');
    expect(app.supportedLocales.single.toLanguageTag(), 'zh-Hant-TW');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('未登入時顯示登入頁', (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: LoginScreen(onLoggedIn: () {})));
    await tester.pump();

    // 標題與 Passkey 登入按鈕應存在（現行登入頁以 passkey 為主，
    // 不再有內建帳號密碼表單）。
    expect(find.text('AssetPilot'), findsOneWidget);
    expect(find.text('使用 Passkey 登入'), findsOneWidget);
  });
}
