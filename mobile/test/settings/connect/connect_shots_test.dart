// AI 工具、API 與 Webhook 的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'dart:io';

import 'package:assetpilot/screens/settings/ai/ai_tools_screen.dart';
import 'package:assetpilot/screens/settings/api/api_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../reports/report_shell.dart';
import '../settings_shots_test.dart'
    show draw, looks, settle, settleOffline, tallIos, tallNarrow, tallPad;
import 'connect_fixture.dart';

const _pages = [
  (tallIos, Brightness.light, 1.0),
  (Device.android, Brightness.dark, 1.0),
  (tallPad, Brightness.light, 1.0),
  (tallNarrow, Brightness.light, 2.0),
];

const _phones = [
  (Device.iphone, Brightness.light, 1.0),
  (Device.android, Brightness.dark, 1.0),
  (Device.narrow, Brightness.light, 2.0),
];

/// 捲過頭的列還留著，但沒有畫在畫面上，要跳過。
Finder _shown(String text) => find.byElementPredicate(
  (element) =>
      element.widget is Text &&
      (element.widget as Text).data == text &&
      ((element.renderObject as RenderBox?)?.hasSize ?? false),
);

void main() {
  // 手機有內建的等寬字，測試沒有。電腦上有就借來用，圖才看得出怎麼換行。
  setUpAll(() async {
    final font = File('/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf');
    if (!font.existsSync()) return;
    final loader = FontLoader('monospace')
      ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
    await loader.load();
  });

  late ConnectServer server;
  setUp(() async {
    server = ConnectServer();
    await server.install();
  });

  Widget ai() => const AiToolsScreen();
  Widget api() => const ApiIntegrationScreen();

  /// 照順序按下去，看不到的先捲過去。
  Future<void> Function() steps(
    WidgetTester tester,
    List<String> texts, {
    String? name,
  }) => () async {
    for (final text in texts) {
      final target = _shown(text);
      for (var i = 0; i < 40 && target.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).last, const Offset(0, -250));
        await tester.pump();
      }
      await tester.ensureVisible(target.last);
      await tester.pump();
      await tester.tap(target.last);
      await settle(tester);
    }
    if (name == null) return;
    await tester.enterText(find.byType(TextField).last, name);
    await settle(tester);
  };

  testWidgets('主要的兩頁', (tester) async {
    await draw(tester, 'ai', ai, looks);
    await draw(tester, 'api', api, looks);
  });

  testWidgets('沒有資料、離線、讀不到', (tester) async {
    server
      ..connections = []
      ..credentials = []
      ..tokens = []
      ..hooks = [];
    await draw(tester, 'ai-empty', ai, [looks[0], looks[6]]);
    await draw(tester, 'api-empty', api, [looks[0], looks[6]]);
    server.down = true;
    for (final (name, page) in [('ai', ai), ('api', api)]) {
      await draw(
        tester,
        '$name-offline',
        page,
        looks.take(1),
        act: () => settleOffline(tester),
      );
    }
  });

  testWidgets('打開一筆', (tester) async {
    server.hooks.first['url'] =
        'https://hooks.example.com/very/long/path/that/goes/on/and/on/'
        'assetpilot-transactions?key=abcdefghijklmnopqrstuvwxyz';
    for (final (name, page, texts) in [
      ('ai-link', ai, ['ChatGPT']),
      ('ai-link-changed', ai, ['ChatGPT', '查詢預算']),
      ('token', api, ['家裡的自動化']),
      ('token-edit', api, ['家裡的自動化', '編輯']),
      ('ai-more', ai, ['進階：個人憑證', '已經不能用的（1）']),
      ('api-more', api, ['已經不能用的（2）', '怎麼確認是 AssetPilot 送的']),
      ('token-new', api, ['新增權杖', '建立權杖']),
      ('hook-new', api, ['新增 Webhook', '建立 Webhook']),
    ]) {
      await draw(tester, name, page, _pages, act: steps(tester, texts));
    }
    await draw(
      tester,
      'hook',
      api,
      _pages,
      act: () async {
        await tester.tap(find.byKey(const ValueKey('hook-h1')));
        await settle(tester);
      },
    );
  });

  testWidgets('確認與只顯示一次的內容', (tester) async {
    await draw(
      tester,
      'token-revoke',
      api,
      _phones,
      act: steps(tester, ['家裡的自動化', '撤銷']),
    );
    for (final (name, page, texts, words, submit) in [
      ('once-token', api, ['新增權杖'], '家裡', '建立權杖'),
      (
        'once-hook',
        api,
        ['新增 Webhook'],
        'https://new.example.com',
        '建立 Webhook',
      ),
      ('once-credential', ai, ['進階：個人憑證', '新增憑證'], '筆電', '建立憑證'),
    ]) {
      await draw(
        tester,
        name,
        page,
        _phones,
        act: () async {
          await steps(tester, texts, name: words)();
          await steps(tester, [submit])();
          // 還沒存好就按返回，出現自己確認的勾選。
          await tester.binding.handlePopRoute();
        },
      );
    }
  });

  testWidgets('建立時沒收到回應', (tester) async {
    await draw(
      tester,
      'token-lost',
      api,
      [(Device.iphone, Brightness.light, 1.0)],
      act: () async {
        server.lost.add('POST /api/user/api-tokens');
        await steps(tester, ['新增權杖'], name: '家裡')();
        await steps(tester, ['建立權杖'])();
      },
    );
  });
}
