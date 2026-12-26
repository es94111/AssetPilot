// 新的 App 連到還沒更新的伺服器（v7.0.1）。那時沒有 /api/home、/api/net-worth、
// /api/accounts/{id}/history、/api/user/settings/home，也不能改名或刪除帳本。
// 不認得的路徑回 404 網頁；路徑對、方法不對回 405。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/screens/accounts/account_saver.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/add/plain_error.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/plan/budget_source.dart';
import 'package:assetpilot/screens/settings/settings_act.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'accounts/fixture.dart' as fake;
import 'home/fixture.dart' show FakeHomeServer;
import 'plan/fixture.dart';

/// 舊伺服器對不認得的路徑，回的是整個 404 網頁。
http.Response page404() => http.Response(
  '<!DOCTYPE html><html><body>404</body></html>',
  404,
  headers: {'content-type': 'text/html; charset=utf-8'},
);

void main() {
  final api = ApiClient.instance;

  void old(http.Client Function() rest, {List<String>? asked}) {
    ApiClient.testClientFactory = () => MockClient((request) async {
      final path = request.url.path;
      asked?.add(path);
      if (path == '/api/home' ||
          path == '/api/net-worth' ||
          path.endsWith('/history')) {
        return page404();
      }
      return http.Response.fromStream(
        await rest().send(
          http.Request(request.method, request.url)
            ..headers.addAll(request.headers)
            ..bodyBytes = request.bodyBytes,
        ),
      );
    });
  }

  Future<ApiException> failure(http.Response answer, [String? path]) async {
    ApiClient.testClientFactory = () => MockClient((_) async => answer);
    addTearDown(() => ApiClient.testClientFactory = null);
    try {
      await (path == null ? api.home() : api.accountDetail(path));
    } on ApiException catch (error) {
      return error;
    }
    throw StateError('應該要失敗');
  }

  test('分得出沒有這個功能、資料不在、沒有權限', () async {
    expect((await failure(page404())).serverOld, isTrue);
    expect((await failure(reply({'error': 'x'}, 405))).serverOld, isTrue);
    // 帳本被刪掉也是 404，不是伺服器舊。
    final gone = await failure(reply({'error': '找不到帳本或沒有存取權'}, 404));
    expect(gone.serverOld, isFalse);
    // 也不是「那一筆已經刪掉了」，所以不能留著 404。
    expect((gone.statusCode, gone.code), (403, ApiException.ledgerGone));
    final account = await failure(reply({'error': '找不到帳戶'}, 404), 'a');
    expect((account.statusCode, account.serverOld), (404, false));
    expect((await failure(reply({'error': 'x'}, 403))).serverOld, isFalse);
  });

  test('說明寫伺服器要更新，不說資料不見或沒有權限', () async {
    final error = await failure(page404());
    for (final text in [
      plainError(error),
      readFailure(error),
      actProblem(error).text,
    ]) {
      expect(text, contains('伺服器還是舊的版本'));
      expect(text, contains('請管理員更新'));
      expect(text, isNot(contains('權限')));
    }
    // 刪除時 404 平常當成已經刪好，伺服器不認得時不能這樣說。
    await expectLater(
      goneIsDone(() => Future.error(error)),
      throwsA(isA<ApiException>()),
    );
  });

  testWidgets('首頁說清楚原因，不會自己一直重試', (tester) async {
    final server = FakeHomeServer()..install();
    final asked = <String>[];
    old(() => MockClient(server.handle), asked: asked);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const DashboardScreen(preferenceUserId: 'demo'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('伺服器還是舊的版本', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('記帳和其他頁面照常能用'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    expect(asked.where((path) => path == '/api/home'), hasLength(1));
  });

  testWidgets('帳戶頁照常列出帳戶，只有總資產說明原因', (tester) async {
    final server = fake.AccountServer();
    await fake.show(tester, server, const AccountsScreen());
    final normal = ApiClient.testClientFactory!;
    old(normal);
    fake.ledgerChanged();
    await fake.wait(tester, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const AccountsScreen(),
      ),
    );
    await fake.wait(tester, 2);
    expect(find.text('薪轉戶'), findsWidgets);
    expect(find.textContaining('暫時算不出總資產'), findsOneWidget);
    expect(find.textContaining('權限'), findsNothing);
  });

  testWidgets('預算頁改用舊的儀表板，數字照樣正確', (tester) async {
    final server = PlanServer()..start();
    server.others['/api/dashboard'] = (request) => {
      'yearMonth': request.url.queryParameters['yearMonth'],
      'income': 68000,
      'expense': 21000,
      'net': 47000,
      'todayExpense': 0,
      'bankBalance': 0,
      'stockMarketValue': 0,
      'recent': <Object>[],
      'catBreakdown': [
        {
          'categoryId': 'lunch',
          'name': '午餐',
          'color': '#f00',
          'total': 900,
          'parentId': 'food',
          'parentName': '餐飲',
          'parentColor': '#0f0',
        },
        {
          'categoryId': 'dinner',
          'name': '晚餐',
          'color': '#f00',
          'total': 600,
          'parentId': 'food',
          'parentName': '餐飲',
          'parentColor': '#0f0',
        },
      ],
    };
    old(() => MockClient(server.handle));
    final source = BudgetSource()..start();
    addTearDown(source.dispose);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(source.error, isNull);
    final data = source.data!;
    expect(data.month, DateTime(2026, 12));
    expect(data.home.expense, 21000);
    expect(data.budgets, isNotEmpty);
    expect(data.home.expenseCategories.single.name, '餐飲');
    expect(data.home.expenseCategories.single.amount, 1500);
    final budget = data.home.budget!;
    expect(budget.total, data.total!.amount);
    expect(budget.left, budget.total - 21000 - budget.fixedLeft);
  });

  testWidgets('每次打開記一筆都要用的時區，問不到時十分鐘內不再問', (tester) async {
    final server = FakeHomeServer()..install();
    final asked = <String>[];
    old(() => MockClient(server.handle), asked: asked);
    var now = DateTime.utc(2026, 12, 24, 4);
    LedgerClock.reset();
    LedgerClock.overrideUtcNow = () => now;
    addTearDown(() {
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
    });
    await LedgerClock.refresh();
    await LedgerClock.refresh();
    expect(asked, ['/api/home']);
    now = now.add(const Duration(minutes: 11));
    ApiClient.testClientFactory = () => MockClient(server.handle);
    await LedgerClock.refresh();
    expect(server.to('/api/home'), hasLength(1), reason: '更新之後就問得到');
    expect(amountsHidden.value, isFalse);
  });
}
