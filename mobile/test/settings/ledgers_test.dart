// 帳本與成員：切換和看分得開、每個角色看得到什麼、改名與刪除的防護。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steps.dart';

const token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

void main() {
  late SettingsServer server;
  late int changed;
  setUp(() async {
    changed = 0;
    server = SettingsServer();
    await server.install();
    await ApiClient.instance.setActiveLedgerId('');
  });

  Future<void> open(
    WidgetTester tester, {
    String? invitation,
    Size size = const Size(400, 6000),
  }) => openPage(
    tester,
    LedgerScreen(invitationToken: invitation, onLedgerChanged: () => changed++),
    size: size,
  );
  String active() => ApiClient.instance.activeLedgerId;
  Finder switchTo(String name) => find.bySemanticsLabel('切換到「$name」');

  testWidgets('按切換才換帳本，點帳本只是看', (tester) async {
    await open(tester);
    expect(find.text('現在用這本'), findsOneWidget, reason: '沒選過就是個人帳本');
    await press(tester, '我們家');
    expect(find.text('你是擁有者：可以記帳、修改，也能邀請和移除成員。'), findsOneWidget);
    expect(active(), '');
    expect(changed, 0);
    await press(tester, find.byTooltip('返回'));

    await press(tester, switchTo('登山社'));
    expect(active(), 'club');
    expect(ApiClient.instance.activeLedgerReadOnly, isTrue);
    expect(changed, 1);
    expect(has('你只能看，不能修改'), findsOneWidget);
    // 個人帳本有自己的代號，換回來也認得。
    await press(tester, switchTo('個人帳本'));
    expect(active(), personalLedger);
    expect(ApiClient.instance.activeLedgerReadOnly, isFalse);
    expect(switchTo('登山社'), findsOneWidget);
    expect(switchTo('個人帳本'), findsNothing);
  });

  testWidgets('平板左邊選、右邊看，也不會換掉現在用的', (tester) async {
    await open(tester, size: const Size(1100, 1600));
    await press(tester, '登山社');
    expect(find.text('你只能看，不能新增或修改。'), findsOneWidget);
    expect(find.text('我的帳本'), findsOneWidget);
    expect(active(), '');
    await press(tester, '改看這本');
    expect(active(), 'club');
  });

  testWidgets('選的帳本已經不在了，回到個人帳本', (tester) async {
    await ApiClient.instance.setActiveLedgerId('gone', readOnly: true);
    await open(tester);
    expect(active(), '');
    expect(changed, 1);
  });

  testWidgets('檢視者看不到任何會被拒絕的按鈕', (tester) async {
    await open(tester);
    await press(tester, '登山社');
    for (final text in ['邀請成員', '改名', '等對方加入', '操作紀錄', '刪除帳本']) {
      expect(find.text(text), findsNothing, reason: text);
    }
    await press(tester, '阿山');
    expect(find.text('存好權限'), findsNothing);
    expect(server.to('GET /api/ledgers/club/audit'), isEmpty);
    expect(server.to('GET /api/ledgers/club/invitations'), isEmpty);

    await press(tester, '離開帳本');
    await press(tester, '離開帳本');
    expect(server.to('POST /api/ledgers/club/leave'), hasLength(1));
    expect(find.text('你離開「登山社」了'), findsOneWidget);
    expect(switchTo('登山社'), findsNothing);
  });

  testWidgets('邀請：信箱要對、寄不出去說原因、重寄與收回', (tester) async {
    await open(tester);
    await press(tester, '我們家');
    await press(tester, '邀請成員');
    await type(tester, '對方的電子郵件', '小華');
    await press(tester, '寄出邀請');
    expect(has('請寫對方的信箱'), findsOneWidget);
    expect(server.writes, isEmpty);
    server.refused['POST /api/ledgers/home/members'] = (
      503,
      {'error': '無法寄送邀請信，請檢查郵件服務設定'},
    );
    await type(tester, '對方的電子郵件', 'hua@example.com');
    await press(tester, find.text('只能看').last);
    await press(tester, '寄出邀請');
    expect(has('邀請信寄不出去'), findsOneWidget);
    await press(tester, '再試一次');
    expect(server.sent('POST /api/ledgers/home/members').last, {
      'email': 'hua@example.com',
      'role': 'viewer',
    });
    expect(find.text('邀請寄給 hua@example.com 了'), findsOneWidget);

    await press(tester, find.bySemanticsLabel('重寄給 auntie@example.com'));
    await press(tester, find.text('重寄').last);
    expect(server.sent('POST /api/ledgers/home/members').last, {
      'email': 'auntie@example.com',
      'role': 'viewer',
    });
    await press(tester, find.bySemanticsLabel('收回給 auntie@example.com 的邀請'));
    await press(tester, find.text('收回').last);
    expect(server.to('DELETE /api/ledgers/home/invitations'), hasLength(1));
    expect(find.text('auntie@example.com'), findsNothing);
  });

  testWidgets('改權限、移除、移交', (tester) async {
    await open(tester);
    await press(tester, '我們家');
    await press(tester, '小美');
    await press(tester, find.text('只能看').last);
    await press(tester, '存好權限');
    expect(server.sent('PATCH /api/ledgers/home/members').single, {
      'userId': 'u2',
      'role': 'viewer',
    });
    expect(find.text('「小美」改成只能看了'), findsOneWidget);

    await press(tester, 'grandpa@example.com');
    await press(tester, '移除');
    expect(has('對方記過的帳會留在這本帳裡'), findsOneWidget);
    await press(tester, '移除');
    expect(server.sent('DELETE /api/ledgers/home/members').single, {
      'userId': 'u3',
    });

    await press(tester, '小美');
    await press(tester, '把帳本交給這個人');
    await press(tester, '交給這個人');
    expect(server.sent('POST /api/ledgers/home/transfer').single, {
      'userId': 'u2',
    });
    // 自己變成可編輯，管理的部分馬上不見。
    expect(find.text('你可以記帳和修改，不能邀請或移除成員。'), findsOneWidget);
    expect(find.text('邀請成員'), findsNothing);
    expect(find.text('離開帳本'), findsOneWidget);
  });

  testWidgets('改名，舊的伺服器說得出來不能改', (tester) async {
    server.old = true;
    await open(tester);
    await press(tester, '我們家');
    await press(tester, '改名');
    await type(tester, '帳本名稱', ' 新家 ');
    await press(tester, '存好');
    expect(has('伺服器版本比較舊'), findsOneWidget);
    server.old = false;
    await press(tester, '再試一次');
    expect(server.sent('PATCH /api/ledgers/home').last, {'name': '新家'});
    expect(find.text('已改名為「新家」'), findsOneWidget);
    expect(find.text('新家'), findsOneWidget);
    await press(tester, find.byTooltip('返回'));
    expect(find.text('新家'), findsOneWidget);
  });

  testWidgets('刪除：還有成員時沒有按鈕，名稱一樣才能按，要確認身分', (tester) async {
    await open(tester);
    await press(tester, '我們家');
    expect(find.text('刪除帳本'), findsNothing);
    expect(has('要先移除其他成員'), findsOneWidget);

    server
      ..members['home'] = server.members['home']!.take(1).toList()
      ..staleLogin = true;
    await ApiClient.instance.setActiveLedgerId('home');
    await open(tester);
    await press(tester, '我們家');
    await press(tester, '刪除帳本');
    expect(has('3 筆交易'), findsOneWidget);
    expect(find.text('先匯出一份'), findsOneWidget);
    expect(enabled(tester, '刪除帳本'), isFalse);
    await tester.enterText(find.byType(TextField), '我們');
    await tester.pump();
    expect(enabled(tester, '刪除帳本'), isFalse);
    await tester.enterText(find.byType(TextField), '我們家');
    await tester.pump();
    await press(tester, '刪除帳本');
    expect(has('要先確認是你本人'), findsOneWidget);
    expect(find.text('重新登入'), findsOneWidget);
    expect(active(), 'home');

    server.staleLogin = false;
    server.members['home'] = [
      ...server.members['home']!,
      memberRow('u7', 'new@example.com', null, 'viewer'),
    ];
    await press(tester, '刪除帳本');
    expect(has('還有其他成員，還沒有刪除'), findsOneWidget);

    server.members['home'] = server.members['home']!.take(1).toList();
    await press(tester, '刪除帳本');
    expect(server.sent('DELETE /api/ledgers/home').last, {
      'confirmName': '我們家',
    });
    expect(find.text('已刪除「我們家」'), findsOneWidget);
    expect(active(), personalLedger, reason: '剛才用的就是它，換回個人帳本');
    expect(find.text('我們家'), findsNothing);
  });

  testWidgets('刪除：舊的伺服器、讀不到筆數、沒收到回應', (tester) async {
    server
      ..members['home'] = server.members['home']!.take(1).toList()
      ..old = true
      ..broken.add('/api/transactions');
    await open(tester);
    await press(tester, '我們家');
    await press(tester, '刪除帳本');
    expect(has('讀不到有幾筆交易'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '我們家');
    await tester.pump();
    await press(tester, '刪除帳本');
    expect(has('伺服器版本比較舊'), findsOneWidget);
    server
      ..old = false
      ..lost.add('DELETE /api/ledgers/home');
    await press(tester, '刪除帳本');
    expect(has('不確定刪除了沒有'), findsOneWidget);
    expect(has('已刪除「'), findsNothing);
  });

  testWidgets('建立以後就用這一本', (tester) async {
    await open(tester);
    await press(tester, find.byTooltip('建立共用帳本'));
    await press(tester, '建立帳本');
    expect(find.text('請寫一個名稱。'), findsOneWidget);
    await type(tester, '帳本名稱', '旅行');
    await press(tester, '建立帳本');
    expect(server.sent('POST /api/ledgers').single, {'name': '旅行'});
    expect(active(), 'new3');
    expect(find.text('「旅行」建立好了，現在用這本記帳'), findsOneWidget);
  });

  testWidgets('邀請連結：先說會看到什麼，按了才加入', (tester) async {
    await open(tester, invitation: token);
    expect(find.text('有人邀請你一起記帳'), findsOneWidget);
    expect(server.writes, isEmpty);
    await press(tester, '加入帳本');
    expect(server.sent('POST /api/ledgers/invitations/accept').single, {
      'token': token,
    });
    expect(active(), 'joined');
    expect(find.text('有人邀請你一起記帳'), findsNothing);
    expect(find.text('朋友旅遊'), findsOneWidget);

    await open(tester, invitation: 'broken');
    expect(find.text('這個邀請不能用了'), findsOneWidget);
    expect(find.text('加入帳本'), findsNothing);
    for (final (status, title) in [
      (404, '這個邀請不能用了'),
      (403, '這封邀請是寄給別的信箱'),
      (409, '你已經在這本帳裡'),
    ]) {
      server.refused['POST /api/ledgers/invitations/accept'] = (
        status,
        {'error': '不行'},
      );
      await open(tester, invitation: token);
      await press(tester, '加入帳本');
      expect(find.text(title), findsOneWidget);
      await press(tester, '知道了');
      expect(find.text(title), findsNothing);
    }
  });
}
