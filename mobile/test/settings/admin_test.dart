// 管理後台：先說有沒有事、只送改過的欄位、危險的事先問、沒做完不說做好了。
import 'package:assetpilot/screens/admin/admin_parts.dart' show ValueList;
import 'package:assetpilot/screens/admin/backup_section.dart';
import 'package:assetpilot/screens/admin_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'admin_replies.dart';
import 'steps.dart';

void main() {
  late SettingsServer server;
  setUp(() async {
    server = SettingsServer()..beAdmin();
    await server.install();
  });

  Future<void> open(
    WidgetTester tester, [
    String? section,
    bool canWrite = true,
  ]) async {
    await openPage(tester, AdminScreen(canWrite: canWrite));
    if (section != null) await press(tester, section);
  }

  Json lastSettings() => server.sent('PUT /api/admin/system-settings').last;

  testWidgets('都正常、有事、沒讀到，三種說法', (tester) async {
    await open(tester);
    expect(find.text('都正常'), findsOneWidget);
    server.admin['push'] = {'enabled': false};
    server.admin['restic'] = {
      ...server.admin['restic'] as Json,
      'lastRun': {
        'status': 'failed',
        'finishedAt': ago(const Duration(hours: 1)),
      },
    };
    await press(tester, find.byTooltip('重新檢查'));
    expect(find.text('有 2 件事要處理'), findsOneWidget);
    await press(tester, '自動備份失敗');
    expect(find.byType(BackupSection), findsOneWidget);

    server
      ..admin = adminReplies()
      ..broken.add('/api/admin/server-time');
    await open(tester);
    expect(find.text('還不能確定都正常'), findsOneWidget);
  });

  testWidgets('只能看的管理員：每一區都沒有會被拒絕的按鈕', (tester) async {
    server.beAdmin(superAdmin: false);
    await open(tester, null, false);
    expect(server.to('GET /api/database/restic'), isEmpty);
    for (final section in ['使用者與權限', '註冊與登入', '登入紀錄', '股價更新', '照片', '伺服器時間']) {
      await press(tester, section);
      for (final word in ['存好', '現在更新', '加密以前', '壓縮照片', '比對']) {
        expect(
          find.widgetWithText(TextButton, word),
          findsNothing,
          reason: '$section 不該有 $word',
        );
      }
      expect(find.byType(Checkbox), findsNothing, reason: section);
      await press(tester, find.byTooltip('返回'));
    }
    expect(server.writes, isEmpty);
  });

  testWidgets('來源位址不在名單裡時說沒有權限', (tester) async {
    server.user = {...server.user, 'isAdmin': false};
    await open(tester);
    expect(find.text('都正常'), findsNothing);
    expect(find.text('使用者與權限'), findsNothing);
  });

  testWidgets('股價：只送改過的，數字要對；存別的不會把間隔改回 10', (tester) async {
    await open(tester, '股價更新');
    await type(tester, '多久更新一次（分鐘）', '0');
    await press(tester, '存好修改');
    expect(find.text('填 1 到 1440 的整數。'), findsOneWidget);
    expect(server.writes, isEmpty);
    await type(tester, '多久更新一次（分鐘）', '30');
    await press(tester, '存好修改');
    expect(lastSettings(), {'stockAutoUpdateIntervalMin': 30});
    expect(find.text('已存好'), findsOneWidget);

    await press(tester, '自動更新股價');
    server.lost.add('PUT /api/admin/system-settings');
    await press(tester, '存好修改');
    expect(has('不確定有沒有改好'), findsOneWidget);
    await press(tester, '放棄修改');
    await press(tester, '現在更新');
    expect(has('12 檔裡更新了 11 檔，1 檔沒有抓到'), findsOneWidget);
    // 離開再回來還看得到結果。
    await press(tester, find.byTooltip('返回'));
    await press(tester, '股價更新');
    expect(has('12 檔裡更新了 11 檔'), findsOneWidget);
  });

  testWidgets('照片：大小與位置、加密與壓縮先問', (tester) async {
    await open(tester, '照片');
    await press(tester, '預設（這台主機）');
    await press(tester, 'S3 雲端');
    await press(tester, '存好修改');
    expect(lastSettings(), {'transactionPhotoStorage': 's3'});
    await type(tester, '一張最大（MiB）', '');
    await press(tester, '存好修改');
    expect(lastSettings(), {'transactionPhotoMaxBytes': 0});

    await press(tester, '加密以前的照片');
    expect(has('不能再變回沒有加密'), findsOneWidget);
    await press(tester, '取消');
    expect(server.to('POST /api/admin/transaction-photos/encrypt'), isEmpty);
    await press(tester, '加密以前的照片');
    await press(tester, '加密以前的照片');
    expect(has('加密了 12 張'), findsOneWidget);
    await press(tester, '壓縮照片');
    await press(tester, '壓縮照片');
    expect(has('省下 70 MiB'), findsOneWidget);
  });

  testWidgets('註冊名單挑出看不懂的，位址名單會擋住自己時先問', (tester) async {
    await open(tester, '註冊與登入');
    await type(tester, '可以註冊的信箱', 'a@example.com\n亂寫');
    await press(tester, find.text('存好修改').first);
    expect(has('看不懂 亂寫'), findsOneWidget);
    expect(server.writes, isEmpty);
    await type(tester, '可以註冊的信箱', 'A@example.com, *@example.org');
    await press(tester, find.text('存好修改').first);
    expect(lastSettings(), {
      'allowedRegistrationEmails': ['a@example.com', '*@example.org'],
    });
    expect(has('只有名單上的 2 個信箱或網域能註冊。例外：收到超級管理員寄的帳本邀請'), findsOneWidget);

    await type(tester, '允許的網路位址', '203.0.113.77');
    await press(tester, '存好修改');
    expect(has('名單裡沒有你上次登入的 203.0.113.3'), findsOneWidget);
    await press(tester, '先不要');
    expect(server.writes, hasLength(1));
    await type(tester, '允許的網路位址', '203.0.113.3');
    await press(tester, '存好修改');
    expect(lastSettings(), {
      'adminIpAllowlist': ['203.0.113.3'],
    });
  });

  testWidgets('使用者明細顯示 Apple 帳號的連結狀態', (tester) async {
    final users = server.admin['users'] as List<Json>;
    server.admin['users'] = [
      for (final user in users) {...user, 'appleLinked': user['id'] == 'u2'},
    ];
    await open(tester, '使用者與權限');
    final detail = find.byType(ValueList);

    await press(tester, 'mei@example.com');
    expect(
      tester.widget<ValueList>(detail).items,
      contains(('Apple 帳號', '已連結')),
    );

    await press(tester, find.byTooltip('關閉'));
    await press(tester, 'demo@example.com');
    expect(
      tester.widget<ValueList>(detail).items,
      contains(('Apple 帳號', '沒有連結')),
    );
  });

  testWidgets('改角色：提高權限要確認身分，最後一位說得出原因', (tester) async {
    server.staleLogin = true;
    await open(tester, '使用者與權限');
    await press(tester, 'grandpa@example.com');
    await press(tester, '改成超級管理員');
    await press(tester, '改成超級管理員');
    expect(has('請重新登入，五分鐘內'), findsOneWidget);
    expect(find.text('重新登入'), findsOneWidget);
    server.staleLogin = false;
    await press(tester, '改成超級管理員');
    expect(server.sent('PUT /api/admin/users/u3').last, {
      'isAdmin': true,
      'adminRole': 'super',
    });
    expect(find.text('已更新 grandpa@example.com 的角色'), findsOneWidget);

    server.refused['PUT /api/admin/users/u2'] = (
      400,
      {'error': 'last_admin_protected'},
    );
    await press(tester, 'mei@example.com');
    await press(tester, '改成一般使用者');
    await press(tester, '改成一般使用者');
    expect(find.text('無法撤銷：這是系統最後一位管理員。'), findsOneWidget);
  });

  testWidgets('唯一的超級管理員不給會失敗的按鈕', (tester) async {
    await open(tester, '使用者與權限');
    await press(tester, 'demo@example.com');
    expect(has('這是唯一的超級管理員'), findsOneWidget);
    expect(find.text('刪除這個使用者'), findsNothing);
  });

  testWidgets('刪除使用者：輸入信箱才能按，沒收到回應不說刪好了', (tester) async {
    server.lost.add('DELETE /api/admin/users/u3');
    await open(tester, '使用者與權限');
    await press(tester, 'grandpa@example.com');
    await press(tester, '刪除這個使用者');
    expect(enabled(tester, '刪除使用者'), isFalse);
    await tester.enterText(find.byType(TextField).last, 'GRANDPA@example.com');
    await tester.pump();
    await press(tester, '刪除使用者');
    expect(has('不確定有沒有改好'), findsOneWidget);
    expect(has('已刪除 '), findsNothing);
    await press(tester, '刪除使用者');
    expect(find.text('已刪除 grandpa@example.com'), findsOneWidget);
    expect(find.text('grandpa@example.com'), findsNothing);
  });

  testWidgets('登入紀錄只看失敗，後面的再看；時間比對', (tester) async {
    server.admin['login-audit'] = {
      'scope': 'all',
      'logs': [
        for (var i = 0; i < 70; i++)
          adminLogin(i, ok: i != 5, reason: 'turnstile_failed'),
      ],
    };
    await open(tester, '登入紀錄');
    expect(find.text('再看 20 筆'), findsOneWidget);
    await press(tester, '篩選');
    await press(tester, '全部結果');
    await press(tester, '只看失敗');
    await press(tester, '看結果');
    expect(find.text('沒有對應的帳號'), findsOneWidget);
    await press(tester, '沒有對應的帳號');
    expect(find.text('失敗・沒有通過真人驗證'), findsOneWidget);
    await press(tester, find.byTooltip('關閉'));
    await press(tester, find.byTooltip('返回'));

    await press(tester, '伺服器時間');
    await press(tester, '和標準時間比對');
    expect(has('問過 time.google.com'), findsOneWidget);
    await press(tester, '清除比對結果');
    expect(server.sent('PUT /api/admin/server-time').single, {'mode': 'reset'});
  });

  testWidgets('還沒存就離開會先問', (tester) async {
    await open(tester, '股價更新');
    await type(tester, '多久更新一次（分鐘）', '30');
    await press(tester, find.byTooltip('返回'));
    expect(find.text('多久更新一次（分鐘）'), findsOneWidget);
    expect(server.writes, isEmpty);
  });
}
