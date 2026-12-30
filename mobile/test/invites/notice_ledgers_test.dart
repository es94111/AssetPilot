// 點了「有人邀請你」「有人加入」的手機通知：打開帳本與成員，不換回個人帳本，
// 填到一半的留著。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../link_fixture.dart';
import 'invite_answers.dart';

void main() {
  testWidgets('點邀請通知不換帳本，直接看到最新的邀請', (tester) async {
    final app = LinkedApp(tester), api = ApiClient.instance;
    await app.open(ledger: 'family', login: true);
    await app.link('assetpilot://transaction/new?type=expense&amount=120');
    final form = tester.state(find.byType(TransactionFormScreen));

    // 上一次讀到以後才寄來的。
    app.server.invites = [inviteRow()];
    await app.tap('ledgers');
    expect(find.byType(LedgerScreen), findsOneWidget);
    expect(find.byType(InviteCard), findsOneWidget);
    expect(api.activeLedgerId, 'family');
    expect(find.textContaining('現在用「個人帳本」'), findsNothing);
    // 再來一則就換成新的，不越疊越多。
    await app.tap('ledgers');
    expect(app.count(LedgerScreen), 1);
    await app.back();
    expect(tester.state(find.byType(TransactionFormScreen)), same(form));
    expect(api.activeLedgerId, 'family');

    // 冷啟動、沒有邀請時也打得開，只看得到帳本清單。
    app.server.invites = [];
    await app.back();
    await app.tap('ledgers');
    expect(find.byType(LedgerScreen), findsOneWidget);
    expect(find.byType(InviteCard), findsNothing);
    expect(find.text('我的帳本'), findsOneWidget);
    await app.back();
    expect(app.navigator.canPop(), isFalse);
  });
}
