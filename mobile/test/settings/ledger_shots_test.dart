// 帳本與成員、分類的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/categories_screen.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../reports/report_shell.dart';
import 'settings_fixture.dart';
import 'settings_shots_test.dart' show draw, looks, settle, tallIos, tapText;

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _narrow200 = (
  Device('w360-long', TargetPlatform.android, Size(360, 2600), 32, 24),
  Brightness.light,
  2.0,
);
const _phones = [
  (Device.iphone, Brightness.light, 1.0),
  (Device.android, Brightness.dark, 1.0),
];

void main() {
  late SettingsServer server;
  setUp(() async {
    server = SettingsServer();
    await server.install();
    await ApiClient.instance.setActiveLedgerId(personalLedger);
  });

  Widget ledgers() => const LedgerScreen();
  Widget categories() => const CategoriesScreen();

  testWidgets('帳本清單與內容', (tester) async {
    await draw(tester, 'ledgers', ledgers, looks);
    await draw(tester, 'ledger-own', ledgers, [
      looks[0],
      looks[1],
      looks[3],
      _narrow200,
    ], act: () => tapText(tester, '我們家'));
    await draw(tester, 'ledger-own', ledgers, [
      looks[6],
    ], act: () => tapText(tester, '我們家'));
    await draw(
      tester,
      'ledger-viewer',
      ledgers,
      looks.take(1),
      act: () => tapText(tester, '登山社'),
    );
  });

  testWidgets('帳本：很多本、只有個人、邀請、離線', (tester) async {
    await draw(tester, 'ledger-invite', () {
      return const LedgerScreen(invitationToken: _token);
    }, _phones);
    server.refused['POST /api/ledgers/invitations/accept'] = (
      403,
      {'error': '請使用收到邀請的電子郵件帳號登入'},
    );
    await draw(
      tester,
      'ledger-invite-wrong',
      () => const LedgerScreen(invitationToken: _token),
      _phones.take(1),
      act: () => tapText(tester, '加入帳本'),
    );
    server.ledgers = [
      ...server.ledgers,
      for (var i = 0; i < 17; i++)
        ledgerRow(
          'many$i',
          i == 3 ? '二〇二六年中央山脈南二段縱走與後勤支援小隊公積金' : '第 ${i + 1} 組公費',
          role: ['owner', 'editor', 'viewer'][i % 3],
          members: i + 2,
        ),
    ];
    await draw(tester, 'ledgers-many', ledgers, [looks[0], looks[6]]);
    server.ledgers = server.ledgers.take(1).toList();
    await draw(tester, 'ledgers-personal', ledgers, _phones);
    server.broken.add('/api/ledgers');
    await draw(tester, 'ledgers-broken', ledgers, _phones.take(1));
  });

  testWidgets('帳本：面板與確認', (tester) async {
    Future<void> show(String name, List<String> steps) => draw(
      tester,
      'sheet-$name',
      ledgers,
      _phones,
      act: () async {
        for (final step in steps) {
          if (find.text(step).evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              find.text(step),
              250,
              scrollable: find.byType(Scrollable).last,
            );
          }
          await tapText(tester, step);
        }
      },
    );
    await show('invite', ['我們家', '邀請成員']);
    await show('member', ['我們家', '小美']);
    await show('remove', ['我們家', '小美', '移除']);
    await show('rename', ['我們家', '改名']);
    server.members['home'] = server.members['home']!.take(1).toList();
    await show('ledger-delete', ['我們家', '刪除帳本']);
    await draw(
      tester,
      'sheet-ledger-delete',
      ledgers,
      [_narrow200],
      act: () async {
        await tapText(tester, '我們家');
        await tapText(tester, '刪除帳本');
      },
    );
  });

  testWidgets('分類', (tester) async {
    await draw(tester, 'categories', categories, looks);
    server.old = true;
    await draw(tester, 'categories-old', categories, looks.take(1));
    server
      ..old = false
      ..categories = [
        for (var p = 0; p < 12; p++) ...[
          category('p$p', p == 1 ? '給阿公阿嬤與長輩們的孝親費與各種節日紅包' : '大類 ${p + 1}'),
          for (var c = 0; c < 4; c++)
            category('p$p-$c', '小類 ${c + 1}', parent: 'p$p', all: 9, year: 3),
        ],
      ];
    await draw(tester, 'categories-many', categories, looks.take(1));
    await draw(
      tester,
      'categories-search',
      categories,
      _phones.take(1),
      act: () async {
        await tester.enterText(find.byType(TextField), '找不到');
        await settle(tester);
      },
    );
    server.categories = [];
    await draw(tester, 'categories-empty', categories, _phones);
    await ApiClient.instance.setActiveLedgerId('club', readOnly: true);
    await draw(tester, 'categories-empty-viewer', categories, _phones.take(1));
    server.categories = demoCategories();
    await draw(tester, 'categories-viewer', categories, _phones.take(1));
  });

  testWidgets('分類：表單、排序、刪除', (tester) async {
    Future<void> show(
      String name,
      List<String> steps, [
      List<(Device, Brightness, double)> looks = _phones,
    ]) => draw(
      tester,
      'category-$name',
      categories,
      looks,
      act: () async {
        for (final step in steps) {
          if (step == '刪除') {
            await tester.tap(find.byTooltip('刪除'));
            await settle(tester);
          } else if (step == '＋') {
            await tester.tap(find.byTooltip('新增分類'));
            await settle(tester);
          } else {
            await tapText(tester, step);
          }
        }
      },
    );
    await show(
      'edit',
      ['午餐'],
      [..._phones, _narrow200, (Device.tablet, Brightness.light, 1.0)],
    );
    await show('parent', ['餐飲'], _phones.take(1).toList());
    await show('add', ['＋']);
    await show('arrange', ['調整順序'], [..._phones, _narrow200]);
    await show('delete-used', ['計程車', '刪除'], [..._phones, _narrow200]);
    await show('delete-free', ['停車費', '刪除'], _phones.take(1).toList());
    server.rules = [
      {'categoryId': 'taxi', 'note': '上班計程車', 'isActive': true},
    ];
    await show('delete-rule', ['交通', '刪除'], [(tallIos, Brightness.light, 1.0)]);
  });
}
