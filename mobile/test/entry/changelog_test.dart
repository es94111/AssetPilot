// 版本資訊：有沒有新的 App、去哪裡更新、每一版改了什麼。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/screens/changelog_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../ui/tx_fixture.dart' show Json;
import 'more_fixture.dart';

/// 專案真正的更新紀錄，停在 v7.0.1，之後發布新版時測試不用跟著改。加上伺服器會補的欄位
/// （server/internal/publicapi/changelog.go）。
Json realNotes({List<Json> newer = const []}) {
  final file = [
    '../changelog.json',
    'changelog.json',
  ].map(File.new).firstWhere((file) => file.existsSync());
  final data = jsonDecode(file.readAsStringSync()) as Json;
  const local = '7.0.1';
  final releases = (data['releases'] as List).skipWhile(
    (release) => (release as Json)['version'] != local,
  );
  final latest = newer.isEmpty ? local : newer.first['version'];
  return {
    'currentVersion': latest,
    'releases': [...newer, ...releases],
    'localCurrentVersion': local,
    'latestVersion': latest,
    'updateAvailable': newer.isNotEmpty,
    'availableReleases': newer,
  };
}

Json release(String version, {bool serverOnly = false, List<Json>? changes}) =>
    {
      'version': version,
      'date': '2026-12-25',
      'title': '$version 的標題',
      'type': 'new',
      if (serverOnly) 'serverOnly': true,
      'changes':
          changes ??
          [
            {'tag': 'fixed', 'text': '修好了 `A`'},
            {'tag': 'new', 'text': '多了 B'},
            {'tag': 'security', 'text': '補了 C'},
          ],
    };

void installed(String version) => PackageInfo.setMockInitialValues(
  appName: 'AssetPilot',
  packageName: 'com.assetpilot.assetpilot',
  version: version,
  buildNumber: '1',
  buildSignature: '',
);

const updateSource = '請回到原本安裝 AssetPilot 的地方查看更新。';

void main() {
  Future<void> open(
    WidgetTester tester, {
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    tester.view.physicalSize = const Size(412, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light)
            .copyWith(platform: platform),
        home: const ChangelogScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 提示要等幾秒才會收起來，測試結束前讓它跑完。
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  testWidgets('已是最新版時不出現更新按鈕，新的排在前面', (tester) async {
    installed('7.0.1');
    await signIn(tester, changelog: realNotes());
    await open(tester);
    expect(find.text('目前版本 v7.0.1'), findsOneWidget);
    expect(find.text('已是最新版本'), findsOneWidget);
    expect(find.textContaining(updateSource), findsNothing);
    expect(
      tester.getTopLeft(find.text('修正預填日期、預算與重複記帳')).dy,
      lessThan(tester.getTopLeft(find.text('伺服器改寫，更快、更省資源')).dy),
    );
  });

  testWidgets('Android 有新版時引導回原安裝來源', (tester) async {
    installed('7.0.1');
    await signIn(tester, changelog: realNotes(newer: [release('7.1.0')]));
    await open(tester);
    expect(find.text('有新版本 v7.1.0 可更新'), findsOneWidget);
    expect(find.text('新版本改了什麼'), findsOneWidget);
    expect(find.text('你的版本已經有的'), findsOneWidget);
    // 種類用中文，同一種排在一起，新增在修正前面。
    expect(find.text('修好了 A'), findsOneWidget);
    expect(find.text('安全性'), findsWidgets);
    expect(
      tester.getTopLeft(find.text('多了 B')).dy,
      lessThan(tester.getTopLeft(find.text('修好了 A')).dy),
    );
    expect(find.textContaining(updateSource), findsOneWidget);
    expect(find.textContaining('Google Play'), findsNothing);
  });

  testWidgets('iPhone 有新版時引導回原安裝來源', (tester) async {
    installed('7.0.1');
    await signIn(tester, changelog: realNotes(newer: [release('7.1.0')]));
    await open(tester, platform: TargetPlatform.iOS);
    expect(find.textContaining(updateSource), findsOneWidget);
    expect(find.textContaining('App Store'), findsNothing);
    expect(find.textContaining('TestFlight'), findsNothing);
    expect(find.textContaining('Google Play'), findsNothing);
  });

  testWidgets('只更新伺服器的版本，不叫人去更新 App', (tester) async {
    installed('7.0.1');
    await signIn(
      tester,
      changelog: realNotes(newer: [release('7.2.0', serverOnly: true)]),
    );
    await open(tester);
    expect(find.text('已是最新版本'), findsOneWidget);
    expect(find.textContaining(updateSource), findsNothing);
    expect(find.text('v7.2.0 · 2026/12/25 · 只更新伺服器和網頁'), findsOneWidget);
  });

  testWidgets('項目多的先收起來，更早的版本按了才列', (tester) async {
    installed('7.0.1');
    await signIn(
      tester,
      changelog: {
        'currentVersion': '7.0.1',
        'releases': [
          release(
            '7.0.1',
            changes: [
              for (var n = 1; n <= 9; n++) {'tag': 'new', 'text': '第 $n 項'},
            ],
          ),
          for (var n = 0; n < 12; n++)
            release(
              '6.$n.0',
              changes: [
                {'tag': 'fixed', 'text': '小修正'},
              ],
            ),
        ],
      },
    );
    await open(tester);
    expect(find.text('第 4 項'), findsOneWidget);
    expect(find.text('第 5 項'), findsNothing);
    await tester.tap(find.text('看全部 9 項'));
    await tester.pumpAndSettle();
    expect(find.text('第 9 項'), findsOneWidget);

    expect(find.text('6.2.0 的標題'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('看更早的版本'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('看更早的版本'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('6.0.0 的標題'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('看更早的版本'), findsNothing);
  });

  testWidgets('沒有網路時還是看得到自己的版本，能再試一次', (tester) async {
    installed('7.0.1');
    await signIn(tester, online: false);
    await open(tester);
    expect(find.text('目前版本 v7.0.1'), findsOneWidget);
    await waitForRetries(tester);
    expect(find.text('已是最新版本'), findsNothing);
    expect(find.text('讀取版本資訊失敗'), findsOneWidget);

    await signIn(tester, changelog: realNotes());
    await tester.tap(find.text('再試一次'));
    await tester.pumpAndSettle();
    expect(find.text('已是最新版本'), findsOneWidget);

    // 重新檢查失敗時，原本的內容還在。
    await signIn(tester, online: false);
    await tester.tap(find.byTooltip('重新檢查'));
    await tester.pump();
    await waitForRetries(tester);
    expect(find.textContaining('現在查不到有沒有新版本'), findsOneWidget);
    expect(find.text('修正預填日期、預算與重複記帳'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('重新檢查會請伺服器重抓，查完說結果', (tester) async {
    installed('7.0.1');
    final calls = await signIn(tester, changelog: realNotes());
    await open(tester);
    await tester.tap(find.byTooltip('重新檢查'));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call == 'GET /api/changelog'), hasLength(2));
    expect(find.text('已是最新版本'), findsNWidgets(2));
    await finish(tester);
  });

  testWidgets('伺服器沒有更新紀錄時，不說已是最新版本', (tester) async {
    installed('7.0.1');
    await signIn(
      tester,
      changelog: {'currentVersion': '0.0', 'releases': <Object>[]},
    );
    await open(tester);
    expect(find.text('目前沒有更新內容'), findsOneWidget);
    expect(find.text('已是最新版本'), findsNothing);
  });

  test('版號照數字比，不照文字比', () {
    expect(compareVersions('6.10.0', '6.9.1'), greaterThan(0));
    expect(compareVersions('7.0', '7.0.0'), 0);
    expect(compareVersions('6.19.0', '7.0.0'), lessThan(0));
  });
}
