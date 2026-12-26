// 匯入：選檔、預覽、送出、結果，和沒收到回應時查出真正的結果。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/screens/transfer/import_job.dart';
import 'package:assetpilot/screens/transfer/transfer_screen.dart';
import 'package:assetpilot/ui/preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixture.dart';

String row(Object amount, String note) => '2026-01-02,支出,$amount,錢包,$note\r\n';

/// 手機一次只開一個檔案視窗，開著的時候再問就是沒有挑。
class _OneDialog extends FakeFileExchange {
  _OneDialog(this.file);

  final PickedFile file;
  final chosen = Completer<void>();

  @override
  Future<PickedFile?> pick({required List<String> extensions}) async {
    if (asked++ > 0) return null;
    await chosen.future;
    return file;
  }
}

void main() {
  late TransferServer server;
  final api = ApiClient.instance;

  Future<void> open(WidgetTester tester) async {
    await openPage(tester, const TransferScreen());
    await settleFiles(tester);
  }

  /// 打開頁面，選好檔案。
  Future<void> choose(
    WidgetTester tester,
    Object content, {
    String name = '交易.csv',
  }) async {
    server.willPick(content, name: name);
    await pressFiles(
      tester,
      has('選擇 CSV 檔案').evaluate().isNotEmpty
          ? '選擇 CSV 檔案'
          : has('再匯入一個檔案').evaluate().isNotEmpty
          ? '再匯入一個檔案'
          : '換一個',
    );
  }

  /// 讓查詢結果的計時走一段時間。
  Future<void> wait(WidgetTester tester, int seconds) async {
    for (var i = 0; i < seconds; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  setUp(() async {
    server = TransferServer();
    await server.install();
    await api.init();
  });

  testWidgets('看得到會新增幾筆、存進哪一本，匯入後三個數字加起來等於全部', (tester) async {
    server.booked = [
      {
        'date': '2026-01-02',
        'type': 'expense',
        'amount': 5,
        'accountId': 'a',
        'categoryId': null,
        'note': '已經有',
        'currency': 'TWD',
      },
    ];
    await open(tester);
    await choose(
      tester,
      '$header${row(5, '已經有')}${row(7, '新的')}壞,支出,9,錢包,看不懂\r\n',
    );
    expect(has('會新增 1 筆'), findsOneWidget);
    expect(has('大約略過 1 筆'), findsOneWidget);
    expect(has('第 4 列：日期看不懂'), findsOneWidget);
    expect(has('會存進「個人帳本」'), findsOneWidget);
    expect(server.imports, isEmpty);

    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    final sent = server.imports.single;
    expect(sent.path, '/api/transactions/import');
    expect(sent.ledger, '');
    expect(sent.rows[1], {
      '日期': '2026-01-02',
      '類型': '支出',
      '金額': '7',
      '帳戶': '錢包',
      '備註': '新的',
    });
    expect(find.text('交易.csv 匯入完成'), findsOneWidget);
    expect(find.text('匯入成功：2 筆'), findsOneWidget);
    expect(find.text('錯誤：1 筆'), findsOneWidget);
    expect(has('第 4 列：日期不存在'), findsOneWidget);
    expect(find.text('自動建立帳戶：新帳戶'), findsOneWidget);
    expect(find.text('去看交易'), findsOneWidget);

    await pressFiles(tester, '下載沒成功的 1 列');
    final file = server.files.saved.single;
    expect(file.name, '交易-沒成功的.csv');
    expect(
      utf8.decode(file.bytes),
      '日期,類型,金額,帳戶,備註,錯誤原因\r\n'
              '壞,支出,9,錢包,看不懂,"日期不存在，或格式不是 YYYY-MM-DD"\r\n'
          .replaceAll('"', ''),
    );
  });

  testWidgets('連按兩下選檔案：第二下不算，第一個視窗挑的檔案照樣讀進來', (tester) async {
    await open(tester);
    server.willPick('$header${row(7, '新的')}', name: '交易.csv');
    final phone = _OneDialog(server.files.next!);
    FileExchange.instance = phone;
    await press(tester, '選擇 CSV 檔案');
    await press(tester, '選擇 CSV 檔案');
    expect(phone.asked, 2);
    phone.chosen.complete();
    await settleFiles(tester);
    expect(has('會新增 1 筆'), findsOneWidget);
  });

  testWidgets('下載沒成功的：存檔的時候連按兩下，只存一次，也不會說沒有存好', (tester) async {
    final slow = server.files.hold = Completer<void>();
    await open(tester);
    await choose(tester, '$header${row(7, '新的')}壞,支出,9,錢包,看不懂\r\n');
    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    for (var i = 0; i < 2; i++) {
      await press(tester, '下載沒成功的 1 列');
      for (var n = 0; n < 200 && server.files.asked <= i; n++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
        if (i == 1 && n > 20) break; // 第二次不該再問，等一下就好
      }
    }
    expect(server.files.asked, 1);
    slow.complete();
    await settleFiles(tester);
    expect(server.files.saved, hasLength(1));
    expect(enabled(tester, '下載沒成功的 1 列'), isTrue);
  });

  testWidgets('別的 App 的檔案：選好類型才能匯入，隱藏金額時預覽也看不到', (tester) async {
    addTearDown(() => amountsHidden.value ? setAmountsHidden(false) : null);
    await open(tester);
    await choose(
      tester,
      '交易日,花費金額,說明\r\n115/12/24,120,午餐\r\n看不懂,80,=晚餐\r\n',
      name: '別的 App.csv',
    );
    expect(has('檔案裡找不到「類型」'), findsOneWidget);
    expect(enabled(tester, '匯入'), isFalse);
    await press(tester, '欄位對應');
    await press(tester, '選擇一欄');
    await press(tester, '每一筆都是支出');
    Navigator.of(tester.element(find.text('類型（必填）'))).pop();
    await settle(tester);
    expect(has('會新增 1 筆'), findsOneWidget);
    expect(find.textContaining('120', findRichText: true), findsOneWidget);
    await setAmountsHidden(true);
    await settle(tester);
    expect(find.textContaining('120', findRichText: true), findsNothing);
    expect(find.textContaining('•••••', findRichText: true), findsWidgets);
    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    expect(server.imports.single.rows.first['日期'], '2026-12-24');
    expect(server.imports.single.rows.first['類型'], '支出');
  });

  testWidgets('匯入失敗時說明原因，檔案還在，可以再按一次', (tester) async {
    await open(tester);
    await choose(tester, header + row(12, '咖啡'));
    Future<void> answer(http.Response response) async {
      server.importAnswer = (_, _) => response;
      await press(tester, '匯入 1 筆');
      await settleFiles(tester);
      expect(find.text('交易.csv'), findsOneWidget);
      expect(enabled(tester, '匯入 1 筆'), isTrue);
    }

    await answer(
      reply({
        'error': 'IMPORT_IN_PROGRESS',
        'message': '您已有匯入進行中，請稍候完成後再試',
      }, 409),
    );
    expect(find.text('您已有匯入進行中，請稍候完成後再試'), findsOneWidget);
    await answer(
      reply({
        'error': '匯入失敗',
        'message': 'terminating connection due to administrator command',
        'failedAt': 'writing',
      }, 500),
    );
    expect(has('資料都沒有寫入'), findsOneWidget);
    expect(has('terminating'), findsNothing);
    await answer(http.Response('<h1>413</h1>', 413));
    expect(has('拆成幾個檔案'), findsOneWidget);
    await answer(reply({'error': '第 3 列含有空字元，檔案可能已經損壞。'}, 400));
    expect(has('第 3 列含有空字元'), findsOneWidget);
    await answer(http.Response('<html>404</html>', 404));
    expect(has('伺服器還是舊的版本'), findsOneWidget);
    expect(has('IMPORT_IN_PROGRESS'), findsNothing);

    server.importAnswer = null;
    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    expect(find.text('匯入成功：1 筆'), findsOneWidget);
  });

  testWidgets('寫好了但回應不見：查操作紀錄說出真正的筆數，不用再匯入一次', (tester) async {
    await open(tester);
    await choose(tester, '$header${row(1, '甲')}${row(2, '乙')}壞,支出,3,,\r\n');
    // 別的匯入留下的紀錄不能當成這一次的。
    server.record(
      'import_transactions',
      metadata: {'rows': 3, 'imported': 3, 'skipped': 0, 'errors': 0},
    );
    server.progress = {
      'active': true,
      'processed': 1,
      'total': 3,
      'phase': 'writing',
      'completedAt': null,
    };
    server.importAnswer = (_, _) => throw const SocketException('lost');
    await press(tester, '匯入 2 筆');
    await settleFiles(tester);
    expect(has('正在向伺服器查這次到底有沒有做完'), findsOneWidget);
    expect(server.imports, hasLength(1));
    // 查的時候不能再送。
    expect(find.text('匯入 2 筆'), findsOneWidget);
    expect(enabled(tester, '匯入 2 筆'), isFalse);

    server.progress = {'active': false};
    server.record(
      'import_transactions',
      metadata: {'rows': 3, 'imported': 1, 'skipped': 2, 'errors': 1},
    );
    await wait(tester, 12);
    expect(find.text('匯入成功：1 筆'), findsOneWidget);
    expect(find.text('略過（帳本已經有）：1 筆'), findsOneWidget);
    expect(find.text('錯誤：1 筆'), findsOneWidget);
    expect(has('回應沒有收完整'), findsOneWidget);
    expect(server.imports, hasLength(1));
  });

  testWidgets('504 與 200 但不是 JSON 都要先查；伺服器沒收到時說可以再按一次', (tester) async {
    await open(tester);
    await choose(tester, header + row(12, '咖啡'));
    for (final odd in [
      http.Response('<html>', 504),
      http.Response('<html>Wi-Fi</html>', 200),
    ]) {
      server.importAnswer = (_, _) => odd;
      await press(tester, '匯入 1 筆');
      await settleFiles(tester);
      expect(has('正在向伺服器查'), findsOneWidget);
      await wait(tester, 12);
      expect(has('伺服器沒有收到這次匯入'), findsOneWidget);
      expect(find.text('交易.csv'), findsOneWidget);
    }
  });

  testWidgets('伺服器還原了就說沒有寫入', (tester) async {
    await open(tester);
    await choose(tester, header + row(12, '咖啡'));
    server.importAnswer = (_, action) {
      server.record(
        action,
        success: false,
        metadata: {'rows': 1, 'failure_stage': 'writing'},
      );
      throw const SocketException('lost');
    };
    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    await wait(tester, 5);
    expect(has('資料都沒有寫入'), findsOneWidget);
  });

  testWidgets('送出以前就連不上：什麼都沒送，說清楚', (tester) async {
    await open(tester);
    await choose(tester, header + row(12, '咖啡'));
    server.down = true;
    await press(tester, '匯入 1 筆');
    await wait(tester, 6);
    expect(has('還沒有送出，什麼都沒有改'), findsOneWidget);
    expect(server.imports, isEmpty);
    expect(find.text('交易.csv'), findsOneWidget);
  });

  testWidgets('舊的伺服器沒有操作紀錄：照樣能匯入，回應不見時說不確定', (tester) async {
    server.noLog = true;
    await open(tester);
    await choose(tester, header + row(12, '咖啡'));
    server.importAnswer = (_, _) => throw const SocketException('lost');
    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    expect(has('不確定有沒有寫入'), findsOneWidget);
    expect(find.text('再查一次'), findsNothing);
  });

  testWidgets('做到一半離開頁面，回來看得到結果；看過的結果下次不再出現', (tester) async {
    await open(tester);
    await choose(tester, header + row(12, '咖啡'));
    final gate = Completer<http.Response>();
    server.importAnswer = (_, _) => gate.future;
    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    expect(has('可以離開這一頁'), findsOneWidget);
    await openPage(tester, const SizedBox());
    await open(tester);
    expect(has('可以離開這一頁'), findsOneWidget);
    expect(find.text('交易.csv'), findsOneWidget);
    gate.complete(
      reply({'imported': 1, 'skipped': 0, 'errors': [], 'warnings': []}),
    );
    await settleFiles(tester);
    expect(find.text('匯入成功：1 筆'), findsOneWidget);
    await openPage(tester, const SizedBox());
    await open(tester);
    expect(find.text('匯入成功：1 筆'), findsNothing);
  });

  testWidgets('App 關掉再打開，接著查上一次的結果；換了人就不查', (tester) async {
    await open(tester);
    await choose(tester, header + row(12, '咖啡'));
    final gate = Completer<http.Response>();
    server.importAnswer = (_, _) => gate.future;
    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    final saved = (await SharedPreferences.getInstance()).getString(
      'assetpilot.transfer.import.v1',
    )!;
    // 只記檔名和筆數，沒有帳目內容。
    expect(saved, isNot(contains('咖啡')));
    // App 被關掉：記憶體裡的都沒了，手機裡的紀錄還在。
    await openPage(tester, const SizedBox());
    ImportJob.instance.clear();
    server.record(
      'import_transactions',
      metadata: {'rows': 1, 'imported': 1, 'skipped': 0, 'errors': 0},
    );
    await open(tester);
    await wait(tester, 3);
    expect(find.text('交易.csv 匯入完成'), findsOneWidget);
    expect(find.text('匯入成功：1 筆'), findsOneWidget);

    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      'assetpilot.transfer.import.v1',
      jsonEncode({...jsonDecode(saved) as Map, 'user': 'u2'}),
    );
    await openPage(tester, const SizedBox());
    await open(tester);
    expect(has('匯入完成'), findsNothing);
    expect(preferences.getString('assetpilot.transfer.import.v1'), isNull);
    gate.complete(okReply);
    await settle(tester);
  });

  testWidgets('App 從背景回來，連線斷了也沒有通知：查到結果就說', (tester) async {
    await open(tester);
    await choose(tester, header + row(12, '咖啡'));
    final gate = Completer<http.Response>();
    server.importAnswer = (_, _) => gate.future;
    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    server.record(
      'import_transactions',
      metadata: {'rows': 1, 'imported': 1, 'skipped': 0, 'errors': 0},
    );
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await wait(tester, 6);
    expect(find.text('匯入成功：1 筆'), findsOneWidget);
    // 晚到的回應不會蓋掉已經查到的結果。
    gate.complete(reply({'error': '匯入失敗'}, 500));
    await settle(tester);
    expect(find.text('匯入成功：1 筆'), findsOneWidget);
  });

  testWidgets('選好檔案後換帳本：收起檔案；送出後換帳本：還是寫進原本那本', (tester) async {
    await open(tester);
    await choose(tester, header + row(12, '咖啡'));
    await api.setActiveLedgerId('home');
    await settleFiles(tester);
    expect(has('帳本換成「我們家」了'), findsOneWidget);
    expect(find.text('交易.csv'), findsNothing);
    await choose(tester, header + row(12, '咖啡'));
    expect(has('會存進共用帳本「我們家」'), findsOneWidget);

    final gate = Completer<http.Response>();
    server.importAnswer = (_, _) => gate.future;
    await press(tester, '匯入 1 筆');
    await api.setActiveLedgerId(personalLedger);
    await settleFiles(tester);
    expect(server.imports.single.ledger, 'home');
    expect(has('匯入到「我們家」'), findsOneWidget);
    gate.complete(reply({'imported': 1, 'skipped': 0, 'errors': []}));
    await settleFiles(tester);
    expect(find.text('匯入成功：1 筆'), findsOneWidget);
    // 這筆在別本帳，這裡看不到，不給會走錯地方的按鈕。
    expect(find.text('去看交易'), findsNothing);
  });

  testWidgets('登出或換了人：上一個人的匯入不再顯示', (tester) async {
    await open(tester);
    await choose(tester, header + row(12, '咖啡'));
    final gate = Completer<http.Response>();
    server.importAnswer = (_, _) => gate.future;
    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    server.refused['GET /api/users/me'] = (401, {'error': '請重新登入'});
    await expectLater(
      api.getMap('/api/users/me'),
      throwsA(isA<ApiException>()),
    );
    gate.complete(reply({'imported': 1, 'skipped': 0, 'errors': []}));
    await settleFiles(tester);
    expect(find.text('匯入成功：1 筆'), findsNothing);
    expect(ImportJob.instance.result, isNull);
  });

  testWidgets('檢視者不能匯入，仍然可以匯出', (tester) async {
    await api.setActiveLedgerId('club', readOnly: true);
    await open(tester);
    expect(has('你在這本帳本只能查看，所以不能匯入'), findsOneWidget);
    expect(find.text('選擇 CSV 檔案'), findsNothing);
    expect(enabled(tester, '匯出 CSV'), isTrue);
  });

  testWidgets('別處送出的匯入還在做：先不能送，做完就可以', (tester) async {
    server.progress = {
      'active': true,
      'processed': 500,
      'total': 2000,
      'phase': 'writing',
      'completedAt': null,
    };
    await open(tester);
    expect(find.text('上一個匯入還在進行'), findsOneWidget);
    expect(has('正在存進帳本。做完以後才能匯入下一個檔案'), findsOneWidget);
    await choose(tester, header + row(12, '咖啡'));
    expect(enabled(tester, '匯入 1 筆'), isFalse);
    server.progress = {'active': false};
    await wait(tester, 3);
    expect(find.text('上一個匯入還在進行'), findsNothing);
    expect(enabled(tester, '匯入 1 筆'), isTrue);
  });

  testWidgets('不能用的檔案說明原因，什麼都沒送', (tester) async {
    await open(tester);
    Future<void> refuse(
      Object content,
      String words, {
      String name = '交易.csv',
      int? size,
    }) async {
      server.willPick(content, name: name, size: size);
      await pressFiles(tester, '選擇 CSV 檔案');
      await waitFor(tester, has(words));
      expect(has(words), findsOneWidget, reason: words);
    }

    await refuse('PK', '這不是 CSV 檔案', name: '帳.xlsx');
    await refuse(header, '檔案太大', size: 10 * 1024 * 1024 + 1);
    await refuse(header, '沒有可以匯入的資料');
    await refuse('$header${row(1, '"24 吋')}${row(2, '好')}', '第 2 列有引號沒有關起來');
    await refuse(header + List.filled(20001, row(1, '')).join(), '檔案太大');
    expect(server.imports, isEmpty);
  });

  testWidgets('一般大小的手機：匯入完看得到結果，不會停在下面的卡片', (tester) async {
    await openPage(tester, const TransferScreen(), size: const Size(393, 852));
    await settleFiles(tester);
    await choose(tester, header + row(12, '咖啡') * 5);
    await tester.scrollUntilVisible(find.text('匯入 5 筆'), 200);
    await press(tester, '匯入 5 筆');
    await settleFiles(tester);
    expect(find.text('匯入成功：5 筆').hitTestable(), findsOneWidget);
  });

  testWidgets('錯誤很多時先看五筆，按了才全部顯示', (tester) async {
    await open(tester);
    await choose(tester, '$header${row(7, '新的')}${'壞,支出,1,,\r\n' * 60}');
    await press(tester, '匯入 1 筆');
    await settleFiles(tester);
    expect(find.text('錯誤：60 筆'), findsOneWidget);
    expect(has('第 7 列：'), findsOneWidget);
    expect(has('第 8 列：'), findsNothing);
    await press(tester, '還有 55 筆，全部顯示');
    expect(has('第 8 列：'), findsOneWidget);
    await press(tester, '只顯示前 5 筆');
    expect(has('第 8 列：'), findsNothing);
  });
}
