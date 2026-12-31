// 擁有者這一側：寄出以後跟對方說一聲、再提醒、過期與被拒絕的再邀請一次。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/steps.dart';
import 'invite_answers.dart' show mailToken;

const _text =
    '我在 AssetPilot 邀請你一起記「我們家」。用 hua@example.com 登入，就會看到邀請：\n'
    'https://asset.shao.one/settings/ledgers?invited=1&openExternalBrowser=1';

void main() {
  late SettingsServer server;
  const members = 'POST /api/ledgers/home/members';

  /// 複製和分享了什麼。
  late List<(String, String)> shared;

  setUp(() async {
    shared = [];
    server = SettingsServer();
    await server.install();
    await ApiClient.instance.setActiveLedgerId('');
  });

  /// 打開自己的帳本「我們家」。
  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(400, 6000),
  }) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        final args = call.arguments;
        if (call.method == 'Clipboard.setData') {
          shared.add(('複製', '${(args as Map)['text']}'));
        } else if (call.method == 'Share.invoke') {
          shared.add(('分享', '$args'));
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await openPage(tester, const LedgerScreen(), size: size);
    if (size.width < 700) await press(tester, '我們家');
  }

  Future<void> invite(WidgetTester tester, String email) async {
    await press(tester, '邀請成員');
    await type(tester, '對方的電子郵件', email);
    await press(tester, '寄出邀請');
  }

  final sheet = find.byType(ApSheet);

  /// 報讀軟體唸的按鈕名稱，看得出是哪一個信箱的。
  Finder remind(String email) =>
      find.bySemanticsLabel(trKey('uiLedgersRemindName', {'email': email}));
  Finder revoke(String email) =>
      find.bySemanticsLabel(trKey('uiLedgersRevokeName', {'email': email}));
  Finder again(String email) => find.bySemanticsLabel(
    trKey('uiLedgersInviteAgainName', {'email': email}),
  );

  testWidgets('D1 D2 信箱要對；寄出後同一個面板換成跟對方說一聲', (tester) async {
    final opened = catchLinks(tester);
    await open(tester);
    await invite(tester, '小華');
    expect(has('請寫對方的信箱'), findsOneWidget);
    expect(server.writes, isEmpty);
    expect(has('用這個信箱登入 AssetPilot，也會直接看到邀請'), findsOneWidget);
    await type(tester, '對方的電子郵件', 'hua@example.com');
    await press(tester, find.text('只能看').last);
    await press(tester, '寄出邀請');
    expect(server.sent(members).single, {
      'email': 'hua@example.com',
      'role': 'viewer',
    });

    expect(sheet, findsOneWidget);
    expect(find.text('邀請好了，跟對方說一聲'), findsOneWidget);
    expect(has('信寄到 hua@example.com 了'), findsOneWidget);
    expect(find.text(_text), findsOneWidget);
    expect(has('轉傳出去也不會讓別人進來'), findsOneWidget);
    expect(find.text('再寄一次信'), findsNothing, reason: '剛寄過');

    await press(tester, '複製文字');
    expect(find.text('複製好了，貼給對方就可以'), findsOneWidget);
    await press(tester, '用別的方式傳');
    expect(shared, [('複製', _text), ('分享', _text)]);
    await press(tester, '用 LINE 傳');
    final line = Uri.parse(opened.single);
    expect('${line.origin}${line.path}', 'https://line.me/R/share');
    expect(line.queryParameters, {'text': _text});
    // 權杖只在信裡，傳出去的文字拿不到。
    expect(_text, isNot(matches(RegExp('[a-f0-9]{64}'))));
    expect(mailToken, hasLength(64));

    await press(tester, '完成');
    expect(sheet, findsNothing);
    expect(find.text('hua@example.com'), findsOneWidget, reason: '清單多一列');
  });

  testWidgets('LINE 或分享打不開：改成複製，還是傳得出去', (tester) async {
    catchLinks(tester, opens: false);
    await open(tester);
    await invite(tester, 'hua@example.com');
    await press(tester, '用 LINE 傳');
    expect(shared, [('複製', _text)]);
    expect(find.text('複製好了，貼給對方就可以'), findsOneWidget);
  });

  testWidgets('D3 信沒寄出去：邀請還在，請他自己傳', (tester) async {
    server.mails = false;
    await open(tester);
    await invite(tester, 'hua@example.com');
    expect(find.text('邀請好了，跟對方說一聲'), findsOneWidget);
    expect(has('但信沒有寄出去'), findsOneWidget);
    expect(has('信寄到'), findsNothing);
    expect(find.text(_text), findsOneWidget);
  });

  testWidgets('D4 等待中：再提醒可以傳文字或再寄一次信，也可以收回', (tester) async {
    await open(tester);
    expect(find.text('只能看・12 月 30 日 20:00 到期'), findsOneWidget);
    await press(tester, remind('auntie@example.com'));
    expect(find.text('再提醒對方一次'), findsOneWidget);
    expect(find.text('對方用 auntie@example.com 登入，就會看到邀請。'), findsOneWidget);
    expect(server.to(members), isEmpty);
    await press(tester, '再寄一次信');
    expect(server.sent(members).single, {
      'email': 'auntie@example.com',
      'role': 'viewer',
    });
    expect(has('信寄到 auntie@example.com 了'), findsOneWidget);

    // 沒收到回應、寄太多次：都說在面板裡，文字照樣可以複製。
    server.lost.add(members);
    await press(tester, '再寄一次信');
    expect(has('不確定有沒有邀請成功'), findsOneWidget);
    expect(has('信寄到 auntie@example.com 了'), findsNothing, reason: '那是上一次的');
    server.refused[members] = (
      429,
      {'error': '今天已經邀請這個信箱好幾次了，請明天再試', 'code': 'invitation_too_soon'},
    );
    await press(tester, '再寄一次信');
    expect(has('今天已經寄給這個信箱好幾次了'), findsOneWidget);
    expect(has('不確定有沒有邀請成功'), findsNothing);
    await press(tester, '複製文字');
    expect(shared, hasLength(1));
    await press(tester, '完成');

    await press(tester, revoke('auntie@example.com'));
    await press(tester, find.text('收回').last);
    expect(server.to('DELETE /api/ledgers/home/invitations'), hasLength(1));
    expect(find.text('auntie@example.com'), findsNothing);
  });

  testWidgets('D4 快到期的寫明天，和對方看到的一樣', (tester) async {
    server.invitations = [
      sentRow('i9', 'soon@example.com', left: const Duration(days: 1)),
    ];
    await open(tester);
    expect(find.text('可編輯・明天 20:00 到期'), findsOneWidget);
  });

  testWidgets('D5 D6 過期和選擇不加入排在後面，再邀請一次先填好', (tester) async {
    server.invitations = [
      sentRow('i2', 'shan@example.com', declined: true),
      sentRow('i3', 'uncle@example.com', left: const Duration(days: -2)),
      ...server.invitations,
    ];
    await open(tester);
    expect(
      server.to('GET /api/ledgers/home/invitations').first.url.query,
      'all=1',
    );
    expect(find.text('可編輯・對方選擇不加入'), findsOneWidget);
    expect(find.text('可編輯・12 月 22 日 20:00 過期了'), findsOneWidget);
    expect(find.text('過期、對方沒有加入的，會在這裡留 30 天。'), findsOneWidget);
    double top(String email) => tester.getTopLeft(find.text(email)).dy;
    expect(top('auntie@example.com'), lessThan(top('shan@example.com')));
    expect(find.text('再提醒'), findsOneWidget);
    expect(find.text('收回'), findsOneWidget);

    await press(tester, again('uncle@example.com'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'uncle@example.com',
    );
    await press(tester, '寄出邀請');
    expect(server.sent(members).single, {
      'email': 'uncle@example.com',
      'role': 'editor',
    });
    expect(find.text('邀請好了，跟對方說一聲'), findsOneWidget);
  });

  testWidgets('D8 寄太多次：已經在等的人可以傳文字，還沒邀請成的照伺服器說的', (tester) async {
    const refused = {
      'error': '今天已經邀請這個信箱好幾次了，請明天再試',
      'code': 'invitation_too_soon',
    };
    await open(tester);
    server.refused[members] = (429, refused);
    await invite(tester, 'Auntie@example.com');
    expect(find.text('再提醒對方一次'), findsOneWidget);
    expect(has('明天再寄。急的話，把文字複製起來自己傳'), findsOneWidget);
    expect(find.text('複製文字'), findsOneWidget);
    await press(tester, '完成');

    server.refused[members] = (429, refused);
    await invite(tester, 'new@example.com');
    expect(has('請明天再試'), findsOneWidget);
    expect(find.text('複製文字'), findsNothing, reason: '還沒有邀請可以提醒');
  });

  testWidgets('D9 D10 已經是成員、邀請自己、沒收到回應：填的內容都留著', (tester) async {
    await open(tester);
    server.refused[members] = (409, {'error': '此電子郵件已是帳本成員'});
    await invite(tester, 'mei@example.com');
    expect(find.text('此電子郵件已是帳本成員'), findsOneWidget);
    server.lost.add(members);
    await type(tester, '對方的電子郵件', 'hua@example.com');
    await press(tester, '再試一次');
    expect(has('「等對方加入」裡有這個信箱，就是好了'), findsOneWidget);
    expect(find.text('hua@example.com'), findsWidgets);
  });

  testWidgets('伺服器還是舊版：寄出就好，不說登入會看到邀請', (tester) async {
    server.oldInvites = true;
    await open(tester);
    await invite(tester, 'hua@example.com');
    expect(sheet, findsNothing);
    expect(find.text('邀請寄給 hua@example.com 了'), findsOneWidget);
    await press(tester, remind('auntie@example.com'));
    expect(find.text('複製文字'), findsNothing);
    expect(has('就會看到邀請'), findsNothing);
    await press(tester, '再寄一次信');
    expect(server.sent(members).last, {
      'email': 'auntie@example.com',
      'role': 'viewer',
    });
    expect(
      find.descendant(
        of: sheet,
        matching: find.text('邀請寄給 auntie@example.com 了'),
      ),
      findsOneWidget,
    );
    await press(tester, '完成');
    server.refused[members] = (503, {'error': '無法寄送邀請信，請檢查郵件服務設定'});
    await invite(tester, 'new@example.com');
    expect(has('邀請信寄不出去'), findsOneWidget);
  });

  testWidgets('操作紀錄說得出有人選擇不加入', (tester) async {
    server.audit = [auditRow('a1', 'invitation.declined', 'invitations')];
    await open(tester);
    expect(find.text(trKey('uiLedgersActDeclined')), findsOneWidget);
  });

  testWidgets('320 寬、兩倍字級、很長的信箱：面板和清單都不溢出', (tester) async {
    server.invitations = [
      sentRow(
        'i9',
        'a.very.long.mailbox.name.that.never.ends@subdomain.example.com',
      ),
      sentRow('i2', 'shan@example.com', declined: true),
    ];
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, size: const Size(320, 9000));
    await press(tester, find.text('再提醒'));
    expect(tester.takeException(), isNull);
    for (final label in ['用 LINE 傳', '複製文字', '用別的方式傳', '再寄一次信', '完成']) {
      expect(find.text(label).hitTestable(), findsOneWidget, reason: label);
    }
  });

  testWidgets('報讀：面板的標題、結果和按鈕都唸得出來', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    await invite(tester, 'hua@example.com');
    final said = tester.getSemantics(has('信寄到 hua@example.com 了'));
    expect(said.flagsCollection.isLiveRegion, isTrue);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await press(tester, '複製文字');
    final copied = tester.getSemantics(find.text('複製好了，貼給對方就可以'));
    expect(copied.flagsCollection.isLiveRegion, isTrue);
    handle.dispose();
  });
}
