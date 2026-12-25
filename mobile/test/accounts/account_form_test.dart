// 新增與編輯帳戶：檢查、只送改過的、沒收到回應、別人剛改過。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/accounts/account_fields.dart';
import 'package:assetpilot/screens/accounts/account_form.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart' show loadAppFonts;
import 'fixture.dart';

const _path = '/api/accounts';

void main() {
  setUpAll(loadAppFonts);

  /// 表單關掉時回傳的結果，還沒關是 'open'。
  late Object? closed;

  Future<void> open(
    WidgetTester tester,
    AccountServer server, [
    String? id,
  ]) async {
    closed = 'open';
    final accounts = [for (final row in server.accounts) Account.fromJson(row)];
    await show(
      tester,
      server,
      // 存好的提示要有頁面才看得到。
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                closed = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => AccountFormScreen(
                      existing: accounts.where((a) => a.id == id).firstOrNull,
                      accounts: accounts,
                    ),
                  ),
                ),
            child: const Text('打開'),
          ),
        ),
      ),
      size: const Size(400, 1400),
    );
    await tester.tap(find.text('打開'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is ApField && w.label == label),
    matching: find.byType(TextField),
  );
  final save = find.byKey(const ValueKey('account-save'));

  Future<void> choose(WidgetTester tester, String label, String option) async {
    await press(
      tester,
      find.byWidgetPredicate((w) => w is ApSelect<String> && w.label == label),
    );
    await press(tester, find.text(option).last);
  }

  testWidgets('新增：缺名稱先說明，補好後只新增一個', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await press(tester, save);
    expect(find.text('請寫帳戶名稱'), findsOneWidget);
    expect(server.writes, isEmpty);

    await tester.enterText(field('帳戶名稱'), ' 旅遊基金 ');
    await tester.enterText(field('期初餘額'), '12,000');
    await press(tester, save);
    expect(find.text('帳戶存好了'), findsOneWidget);
    await wait(tester, 2);
    expect(bodyOf(server.writes.single), {
      'clientRef': matches(RegExp(r'^[a-f0-9]{32}$')),
      'name': '旅遊基金',
      'category': 'bank',
      'currency': 'TWD',
      'initialBalance': 12000,
      'excludeFromTotal': false,
    });
    expect(closed, true);
  });

  testWidgets('新增信用卡：欠款存成負數，扣款帳戶、結帳日、手續費一起送', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await tester.enterText(field('帳戶名稱'), '新卡');
    await choose(tester, '類型', '信用卡');
    await tester.enterText(field('期初欠款'), '3000');
    await choose(tester, '扣款帳戶', '薪轉戶');
    await tester.enterText(field('結帳日'), '15');
    await tester.enterText(field('海外手續費'), '1.5');
    await press(tester, save);
    await wait(tester, 2);
    expect(bodyOf(server.writes.single), {
      'clientRef': matches(RegExp(r'^[a-f0-9]{32}$')),
      'name': '新卡',
      'category': 'credit_card',
      'currency': 'TWD',
      'initialBalance': -3000,
      'excludeFromTotal': false,
      'isActive': true,
      'linkedBankId': 'bank',
      'overseasFeeRate': 1.5,
      'statementClosingDay': 15,
    });
  });

  testWidgets('不合理的數字先說明，不送出', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'card');
    await tester.enterText(field('期初欠款'), '12.5');
    await tester.enterText(field('結帳日'), '32');
    await tester.enterText(field('海外手續費'), '101');
    await press(tester, save);
    expect(find.text('只能寫整數'), findsOneWidget);
    expect(find.text('請寫 1 到 31 的數字'), findsOneWidget);
    expect(find.text('請寫 0 到 100 的數字'), findsOneWidget);
    expect(server.writes, isEmpty);
  });

  test('初始餘額：外幣可以有兩位小數，台幣、日圓只能是整數；沒動到的舊小數不擋', () {
    String? problem(String currency, String text) {
      final fields = AccountFields(null)..currency = currency;
      addTearDown(fields.dispose);
      fields.opening.text = text;
      return fields.openingProblem;
    }

    expect(problem('USD', '1,234.56'), isNull);
    expect(problem('USD', '-0.29'), isNull);
    expect(problem('USD', '1.234'), 'uiAppAccBadOpeningCents');
    expect(problem('USD', '一百'), 'uiAppAccBadOpening');
    expect(problem('TWD', '100.00'), isNull);
    for (final currency in ['TWD', 'JPY']) {
      expect(problem(currency, '100.5'), 'uiAppAccBadOpeningWhole');
    }
    AccountFields old(String currency) {
      final fields = AccountFields(
        Account.fromJson(
          account('a', '帳戶', 'bank', 0, {
            'currency': currency,
            'initialBalance': 100.5,
          }),
        ),
      );
      addTearDown(fields.dispose);
      return fields;
    }

    expect(old('TWD').openingProblem, isNull);
    expect(
      (old('USD')..currency = 'TWD').openingProblem,
      'uiAppAccBadOpeningWhole',
    );
    final typed = old('USD')..opening.text = '1,234.56';
    expect(typed.body()['initialBalance'], 1234.56);
  });

  test('信用卡的初始欠款正負相反；沒改過的小數原樣送回', () {
    Account bank(num opening, [String category = 'credit_card']) =>
        Account.fromJson(
          account('a', '卡', category, 0, {'initialBalance': opening}),
        );
    final fields = AccountFields(bank(-1234.5));
    expect(fields.opening.text, '1234.5');
    expect(fields.openingProblem, isNull);
    expect(fields.body()['initialBalance'], -1234.5);
    // 換成銀行，還是同一個數字，只是寫法不同。
    fields.category = 'bank';
    expect(fields.opening.text, '-1234.5');
    expect(fields.body()['initialBalance'], -1234.5);
    fields.opening.text = '１２３';
    expect(fields.body()['initialBalance'], 123);
    fields.dispose();

    final empty = AccountFields(bank(0));
    expect('${empty.body()['initialBalance']}', '0');
    empty.dispose();
  });

  testWidgets('新帳戶先用平常的幣別', (tester) async {
    final server = AccountServer()
      ..override = (r) => r.url.path.endsWith('/default-currency')
          ? reply({'defaultCurrency': 'JPY'})
          : null;
    await open(tester, server);
    expect(find.text('日圓 JPY'), findsOneWidget);
  });

  testWidgets('編輯只送改過的欄位與版本；沒改就不送', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'card');
    await press(tester, save);
    expect(server.writes, isEmpty);
    expect(closed, false);

    await open(tester, server, 'card');
    await tester.enterText(field('結帳日'), '');
    await press(tester, save);
    await wait(tester, 2);
    expect(bodyOf(server.writes.single), {
      'statementClosingDay': null,
      'expectedUpdatedAt': 1000,
    });
    expect(closed, true);
  });

  testWidgets('有交易的帳戶不能換幣別', (tester) async {
    await open(tester, AccountServer(), 'bank');
    expect(find.text('已經有交易，不能換幣別'), findsOneWidget);
    await press(tester, find.text('台幣 TWD'));
    expect(find.text('美元 USD'), findsNothing);
  });

  testWidgets('新增成功但回應沒送到：查到了就算存好，不會變成兩個', (tester) async {
    final server = AccountServer()..loseReply.add('POST $_path');
    await open(tester, server);
    await tester.enterText(field('帳戶名稱'), '旅遊基金');
    await press(tester, save);
    await wait(tester);
    expect(server.writes, hasLength(1));
    expect(server.accounts.where((a) => a['name'] == '旅遊基金'), hasLength(1));
    expect(closed, true);
  });

  testWidgets('查不到結果時鎖住內容，只能確認，不能再送一次', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    var broken = false;
    server.override = (r) {
      if (r.method == 'POST') broken = true;
      return broken ? reply({'error': 'timeout'}, 504) : null;
    };
    await tester.enterText(field('帳戶名稱'), '旅遊基金');
    await press(tester, save);
    await wait(tester);
    expect(find.text('沒有收到回應，不確定有沒有存到。'), findsOneWidget);
    expect(find.text('確認有沒有存到'), findsOneWidget);
    await press(tester, save);
    await wait(tester);
    expect(server.writes, hasLength(1));

    // 離開前要問。
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('還不確定有沒有存到，要離開嗎？'), findsOneWidget);
    await press(tester, find.text('留在這裡'));

    // 連上後確認沒有存到，才能再送。
    server.override = null;
    await press(tester, save);
    await wait(tester, 2);
    expect(find.text('沒有存到，可以再試一次。'), findsOneWidget);
    expect(server.writes, hasLength(1));
    await press(tester, save);
    await wait(tester, 2);
    expect(server.writes, hasLength(2));
    expect(server.accounts.where((a) => a['name'] == '旅遊基金'), hasLength(1));
    expect(closed, true);
  });

  testWidgets('伺服器晚一點才做完：再按一次也不會變成兩個', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    server.override = (r) =>
        r.method == 'POST' ? reply({'error': 'timeout'}, 504) : null;
    await tester.enterText(field('帳戶名稱'), '旅遊基金');
    await press(tester, save);
    await wait(tester);
    expect(find.text('沒有存到，可以再試一次。'), findsOneWidget);
    server
      ..override = null
      ..accounts = [...server.accounts, account('late', '旅遊基金', 'bank', 0)];
    await press(tester, save);
    await wait(tester, 2);
    expect(server.writes, hasLength(1));
    expect(closed, true);
  });

  testWidgets('沒收到回應後改了內容再送：同一個帳戶換成新的內容', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    // 第一次其實有存到，但確認時還看不到。
    server.override = (r) =>
        r.method == 'POST' ? reply({'error': 'timeout'}, 504) : null;
    await tester.enterText(field('帳戶名稱'), '旅遊基金');
    await press(tester, save);
    await wait(tester);
    final sent = bodyOf(server.to('POST', _path).single);
    server.override = (r) {
      if (r.method != 'POST') return null;
      final late = account('late', '旅遊基金', 'bank', 0, {'updatedAt': 5});
      server.accounts = [...server.accounts, late];
      return reply({...late, 'inserted': false}, 201);
    };
    await tester.enterText(field('帳戶名稱'), '日本旅遊');
    await press(tester, save);
    await wait(tester, 2);
    final again = bodyOf(server.to('POST', _path).last);
    expect(sent['clientRef'], matches(RegExp(r'^[a-f0-9]{32}$')));
    expect(again['clientRef'], sent['clientRef']);
    final put = server.to('PUT', '$_path/late').single;
    expect(bodyOf(put)['name'], '日本旅遊');
    expect(bodyOf(put)['expectedUpdatedAt'], 5);
    expect(closed, true);
  });

  testWidgets('連按兩下只送一次', (tester) async {
    final server = AccountServer();
    final gate = Completer<void>();
    server.hold = (r) => r.method == 'POST' ? gate.future : null;
    await open(tester, server);
    await tester.enterText(field('帳戶名稱'), '旅遊基金');
    await tester.tap(save);
    await tester.pump();
    await tester.tap(save, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 100));
    gate.complete();
    await wait(tester, 2);
    expect(server.to('POST', _path), hasLength(1));
  });

  Future<AccountServer> conflict(WidgetTester tester) async {
    final server = AccountServer();
    await open(tester, server, 'bank');
    server.byId('bank')
      ..['name'] = '薪水戶頭'
      ..['excludeFromTotal'] = true
      ..['updatedAt'] = 2000;
    await tester.enterText(field('帳戶名稱'), '主要帳戶');
    await press(tester, save);
    expect(find.text('這個帳戶剛才被改過'), findsOneWidget);
    expect(find.text('薪水戶頭'), findsOneWidget);
    expect(find.text('主要帳戶'), findsWidgets);
    return server;
  }

  testWidgets('別人剛改過，存我改的：只蓋我改的欄位', (tester) async {
    final server = await conflict(tester);
    await press(tester, find.text('存我改的'));
    await wait(tester, 2);
    expect(bodyOf(server.writes.last), {
      'name': '主要帳戶',
      'expectedUpdatedAt': 2000,
    });
    expect(server.byId('bank')['excludeFromTotal'], true);
    expect(closed, true);
  });

  testWidgets('別人剛改過，改用現在的內容：不送出，繼續編輯', (tester) async {
    final server = await conflict(tester);
    await press(tester, find.text('改用現在的內容'));
    expect(server.writes, hasLength(1));
    expect(tester.widget<TextField>(field('帳戶名稱')).controller!.text, '薪水戶頭');
    expect(server.byId('bank')['name'], '薪水戶頭');
  });

  testWidgets('伺服器說不行時寫出原因，內容留著', (tester) async {
    final server = AccountServer()
      ..override = (r) =>
          r.method == 'PUT' ? reply({'message': '帳戶已有交易，不能變更幣別'}, 422) : null;
    await open(tester, server, 'yen');
    await tester.enterText(field('帳戶名稱'), '日圓');
    await press(tester, save);
    await wait(tester, 2);
    expect(find.text('帳戶已有交易，不能變更幣別'), findsOneWidget);
    expect(tester.widget<TextField>(field('帳戶名稱')).controller!.text, '日圓');
    expect(closed, 'open');
  });

  testWidgets('改到一半離開先問，沒改直接離開', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'bank');
    await tester.enterText(field('帳戶名稱'), '改一半');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await press(tester, find.text('離開'));
    expect(closed, false);
    expect(server.writes, isEmpty);

    await open(tester, server, 'bank');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(closed, isNot('open'));
  });

  testWidgets('打開後 App 換了帳本，仍存到原本那一本', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'bank');
    await tester.enterText(field('帳戶名稱'), '主要帳戶');
    await ApiClient.instance.setActiveLedgerId('shared:2');
    await press(tester, save);
    await wait(tester, 2);
    final http.Request sent = server.writes.single;
    expect(
      sent.headers.values,
      contains('personal:fixture'),
      reason: '${sent.headers}',
    );
  });
}
