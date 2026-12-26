// 標籤、條款、授權與時區的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/screens/about/credits_screen.dart';
import 'package:assetpilot/screens/about/legal_screen.dart';
import 'package:assetpilot/screens/tags/tags_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../reports/report_shell.dart';
import '../settings/settings_shots_test.dart'
    show draw, looks, settle, settleOffline, tallIos, tallNarrow, tapText;
import 'tags_fixture.dart';

const _article = Device('full', TargetPlatform.iOS, Size(393, 9000), 59, 34);
const _bigArticle = Device(
  'w360-full',
  TargetPlatform.android,
  Size(360, 26000),
  32,
  24,
);

void main() {
  late TagsServer server;
  setUp(() async {
    server = TagsServer();
    await server.install();
  });

  TagsScreen tags() => const TagsScreen();

  testWidgets('標籤', (tester) async {
    await draw(tester, 'tags', tags, looks);
  });

  testWidgets('標籤：很多、很長、很大的數字，月份展開，換條件', (tester) async {
    server
      ..tags = [
        tag('family', '二〇二六年中央山脈南二段縱走與後勤支援小隊公積金採買', used: 123456),
        for (var i = 0; i < 16; i++) tag('t$i', '專案 $i', used: 16 - i),
        tag('old', '舊家裝修', active: false),
      ]
      ..stats = {
        ...server.stats,
        'combined': line(987654321, 123456789, 123456),
        'perTag': [
          line(987654321, 123456789, 123456, {'tagId': 'family'}),
        ],
      };
    await draw(
      tester,
      'tags-many',
      tags,
      [
        (tallIos, Brightness.light, 1.0),
        (Device.narrow, Brightness.dark, 1.0),
        (tallNarrow, Brightness.light, 2.0),
      ],
      act: () async {
        if (find.text('今年').evaluate().isEmpty) return;
        await tapText(tester, '2026 年 12 月');
        await tapText(tester, '今年');
        await tapText(tester, '自己選日期');
        await tester.tap(find.widgetWithText(ApChip, '專案 0').first);
        await settle(tester);
        await tester.tap(find.widgetWithText(ApChip, '專案 1').first);
        await settle(tester);
      },
    );
  });

  testWidgets('標籤：空的、只能看、讀不到', (tester) async {
    server.tags = [];
    await draw(tester, 'tags-empty', tags, [
      (Device.iphone, Brightness.light, 1.0),
    ]);
    server.down = true;
    await draw(tester, 'tags-offline', tags, [
      (Device.iphone, Brightness.light, 1.0),
    ], act: () => settleOffline(tester));
  });

  testWidgets('標籤的表單、刪除、兩邊不一樣', (tester) async {
    const phones = [
      (Device.iphone, Brightness.light, 1.0),
      (Device.android, Brightness.dark, 1.0),
      (tallNarrow, Brightness.light, 2.0),
    ];
    Future<void> openForm() async {
      await tester.tap(find.text('家人').first);
      await settle(tester);
    }

    await draw(tester, 'tag-form', tags, phones, act: openForm);
    await draw(
      tester,
      'tag-delete',
      tags,
      phones,
      act: () async {
        await openForm();
        await tester.tap(find.byTooltip('刪除'));
        await settle(tester);
      },
    );
    await draw(
      tester,
      'tag-conflict',
      tags,
      phones,
      act: () async {
        server.edit('family', {'name': '家人', 'color': '#b86713'});
        await openForm();
        await tester.enterText(find.byType(TextField).last, '親戚');
        server.edit('family', {'name': '家裡', 'color': '#279584'});
        await tapText(tester, '存好修改');
        server.edit('family', {'name': '家人'});
      },
    );
  });

  testWidgets('條款與授權', (tester) async {
    for (final (name, page) in <(String, Widget)>[
      ('privacy', const LegalScreen(LegalDocument.privacy)),
      ('terms', const LegalScreen(LegalDocument.terms)),
      ('credits', const CreditsScreen()),
    ]) {
      await draw(tester, name, () => page, [
        (_article, Brightness.light, 1.0),
        (Device.android, Brightness.dark, 1.0),
        (Device.tablet, Brightness.light, 1.0),
        (padWide, Brightness.light, 1.0),
        (_bigArticle, Brightness.light, 2.0),
      ]);
    }
    await draw(
      tester,
      'privacy-contents',
      () {
        return const LegalScreen(LegalDocument.privacy);
      },
      [(Device.iphone, Brightness.light, 1.0)],
      act: () => tapText(tester, '目錄'),
    );
  });
}
