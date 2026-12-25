// 編輯時別的裝置剛改過：不能默默蓋掉，也不能誤報。
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'add_harness.dart';

const _put = 'PUT /api/transactions/old';

void main() {
  setUpAdd();

  Map<String, dynamic> now([Map<String, dynamic> more = const {}]) => {
    'id': 'old',
    'type': 'expense',
    'amount': 420,
    'originalAmount': 420,
    'currency': 'TWD',
    'fxRate': '1',
    'date': '2026-12-20',
    'categoryId': '晚餐',
    'accountId': '現金回饋卡',
    'note': '和風拉麵加蛋',
    'excludeFromStats': false,
    'linkedId': '',
    'updatedAt': 2000,
    'tags': <Object>[],
    ...more,
  };

  Future<(FakeServer, ValueNotifier<Object?>)> edit(
    WidgetTester tester, {
    Map<String, dynamic>? latest,
    int accepts = 2000,
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    http.Response? on(String method, String path, Map<String, dynamic> body) =>
        switch ((method, path)) {
          ('PUT', _) when body['expectedUpdatedAt'] != accepts => reply({
            'error': '此筆已被其他裝置修改，請重新整理後再操作',
            'code': 'OptimisticLockConflict',
          }, 409),
          ('GET', '/api/transactions/old') =>
            latest == null ? reply({'error': 'NotFound'}, 404) : reply(latest),
          _ => null,
        };
    final server = FakeServer(on: on);
    final result = await openAdd(
      tester,
      server,
      TransactionFormScreen(existing: fixtureTxn({'updatedAt': 1000})),
    );
    await press(tester, '500');
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    return (server, result);
  }

  testWidgets('先看現在的內容，選「存我改的」才蓋過去', (tester) async {
    final (server, result) = await edit(tester, latest: now());
    expect(find.text(trKey('uiAddConflictTitle')), findsOneWidget);
    expect(find.text('420'), findsOneWidget);
    expect(find.text('和風拉麵加蛋'), findsOneWidget);
    expect(server.sent(_put), hasLength(1));
    expect(result.value, 'open');
    await tester.tap(find.text(trKey('uiAddConflictUseMine')));
    await tester.pumpAndSettle();
    expect(server.sent(_put).last, containsPair('expectedUpdatedAt', 2000));
    expect(server.sent(_put).last, containsPair('amount', 500));
    expect(result.value, isTrue);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('選「改用現在的內容」：換成最新的，再改再存', (tester) async {
    final (server, result) = await edit(tester, latest: now());
    await tester.tap(find.text(trKey('uiAddConflictUseLatest')));
    await tester.pumpAndSettle();
    expect(shownAmount(tester), '420');
    expect(find.text('和風拉麵加蛋'), findsOneWidget);
    expect(server.sent(_put), hasLength(1), reason: '還沒有按存好');
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    expect(server.sent(_put).last, containsPair('note', '和風拉麵加蛋'));
    expect(server.sent(_put).last, containsPair('expectedUpdatedAt', 2000));
    expect(result.value, isTrue);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('關掉就什麼都不存，內容留著', (tester) async {
    final (server, result) = await edit(tester, latest: now());
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(server.sent(_put), hasLength(1));
    expect(shownAmount(tester), '500');
    expect(result.value, 'open');
  });

  testWidgets('上次其實存到了、只是沒收到回應：內容相同就算存好', (tester) async {
    final (_, result) = await edit(
      tester,
      latest: now({'originalAmount': 500, 'amount': 500, 'note': '和風拉麵'}),
    );
    expect(find.text(trKey('uiAddConflictTitle')), findsNothing);
    expect(result.value, isTrue);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('已經在別的地方刪掉', (tester) async {
    final (_, result) = await edit(tester);
    expect(find.textContaining('NotFound'), findsNothing);
    expect(find.text(trKey('uiAddEditGone')), findsOneWidget);
    expect(result.value, 'open');
  });
}
