// 匯入一份明細：選檔案、選帳戶、看有沒有讀對、送出比對，還有沒收到回應時怎麼辦。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/screens/reconciliation/reconcile_sources.dart';
import 'package:assetpilot/screens/reconciliation/reconciliation_screen.dart';
import 'package:assetpilot/screens/reconciliation/statement_import.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../old_server_test.dart' show page404;
import '../settings/steps.dart' hide Json, reply;
import 'fixture.dart';

const _import = 'POST /api/reconciliation/import';
const _bank = ReconciliationScreen(accountId: 'bank');

class _FullPhone extends FakeFileExchange {
  @override
  Future<PickedFile?> pick({required List<String> extensions}) async =>
      throw FileTrouble('手機沒有空間了');
}

void main() {
  late ReconcileServer server;
  setUp(() => server = ReconcileServer()..start());

  Future<FakeFileExchange> choose(
    WidgetTester tester,
    String text, {
    String name = '玉山銀行_202612.csv',
    List<int>? bytes,
    String button = '選擇檔案',
  }) async {
    final exchange = pickNext(name, text, bytes: bytes);
    await press(tester, button);
    return exchange;
  }

  Future<void> select(WidgetTester tester, String label, String option) async {
    await press(
      tester,
      find.descendant(
        of: find.ancestor(
          of: find.text(label),
          matching: find.byType(ApSelect<String>),
        ),
        matching: find.byType(InkWell),
      ),
    );
    await press(tester, option);
  }

  /// 等得到「重讀歷次對帳」那幾次。
  Future<void> compare(WidgetTester tester) async {
    await press(tester, '開始比對');
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
  }

  Json sent([int index = 0]) => jsonDecode(
    server.to('/api/reconciliation/import', 'POST').elementAt(index).body,
  ) as Json;

  testWidgets('送出的內容：帳戶、欄位、檔名，比對好直接打開結果', (tester) async {
    await openPage(tester, _bank);
    await choose(tester, statementCsv);
    expect(find.text('讀到 3 筆'), findsOneWidget);
    expect(has('12/1–12/10，存入 1 筆、支出 2 筆'), findsOneWidget);
    await compare(tester);

    expect(sent()['accountId'], 'bank');
    expect(sent()['format'], 'csv');
    expect(sent()['sourceKind'], 'bank');
    expect(sent()['filename'], '玉山銀行_202612.csv');
    expect((sent()['profile'] as Map)['skipRows'], isNotNull);
    expect(find.text('對帳結果'), findsOneWidget);
    expect(find.text('帳上比銀行多 875 元'), findsOneWidget);

    // 回到上一頁，這一次已經在歷次對帳裡。
    Navigator.of(tester.element(find.text('對帳結果'))).pop();
    await settle(tester);
    expect(find.text('5 筆差異'), findsOneWidget);
    expect(find.text('玉山銀行_202612.csv'), findsNWidgets(2));
  });

  testWidgets('沒選檔案、沒選帳戶都說得出來，不會送出', (tester) async {
    await openPage(tester, const ReconciliationScreen());
    await press(tester, '開始比對');
    expect(find.text('先選擇銀行明細檔案。'), findsOneWidget);
    await choose(tester, statementCsv);
    await press(tester, '開始比對');
    expect(find.text('選擇這份明細是哪個帳戶的。'), findsOneWidget);
    expect(server.to('/api/reconciliation/import', 'POST'), isEmpty);
  });

  testWidgets('別頁帶來的帳戶已經不在了，要重新選', (tester) async {
    await openPage(tester, const ReconciliationScreen(accountId: 'gone'));
    await choose(tester, statementCsv);
    await press(tester, '開始比對');
    expect(find.text('選擇這份明細是哪個帳戶的。'), findsOneWidget);
  });

  testWidgets('全部帳戶一起比：不送帳戶，也先說明', (tester) async {
    await openPage(tester, _bank);
    await select(tester, '是哪個帳戶的明細', '全部帳戶一起比');
    expect(has('其他帳戶的交易也會列成差異'), findsOneWidget);
    await choose(tester, statementCsv);
    await compare(tester);
    expect(sent().containsKey('accountId'), isFalse);
    expect(has('全部帳戶一起比 · '), findsOneWidget);
  });

  testWidgets('外幣帳戶先說明會用台幣比', (tester) async {
    await openPage(tester, const ReconciliationScreen(accountId: 'usd'));
    expect(has('外幣帳戶會用換算後的台幣金額比對'), findsOneWidget);
  });

  testWidgets('先選檔案再選信用卡，正數改成消費', (tester) async {
    await openPage(tester, const ReconciliationScreen());
    await choose(tester, '日期,說明,金額\n2026/12/01,超商,65\n2026/12/02,退款,-20\n');
    expect(has('存入 1 筆、支出 1 筆'), findsOneWidget);
    expect(find.text('+65'), findsOneWidget);
    await select(tester, '是哪個帳戶的明細', '現金回饋卡');
    expect(find.text('−65'), findsOneWidget);
    expect(find.text('+20'), findsOneWidget);
    await compare(tester);
    expect(sent()['sourceKind'], 'credit_card');
  });

  testWidgets('格式存好以後再選信用卡，正負號照存好的，不會自己換', (tester) async {
    await openPage(tester, const ReconciliationScreen());
    await choose(tester, '日期,說明,金額\n2026/12/01,超商,65\n2026/12/02,退款,-20\n');
    await press(tester, '檔案格式');
    await type(tester, '把這個格式存起來', '我的銀行');
    await press(tester, '存好格式');
    expect(has('用了「我的銀行」'), findsWidgets);
    await select(tester, '是哪個帳戶的明細', '現金回饋卡');
    expect(find.text('+65'), findsOneWidget);
    await compare(tester);
    expect(sent()['profile'], server.formats.single['profile']);
  });

  testWidgets('看不懂的列要先確認才送出，送出的內容沒有那幾列', (tester) async {
    await openPage(tester, _bank);
    await choose(tester, '$statementCsv合計,,"3,320","52,000",\n');
    expect(has('有 1 列看不懂'), findsOneWidget);
    expect(has('第 7 列沒有日期：'), findsOneWidget);
    expect(enabled(tester, '開始比對'), isFalse);
    await press(tester, '略過這 1 列，其他的照樣比對');
    expect(enabled(tester, '開始比對'), isTrue);
    await compare(tester);
    expect(sent()['content'], isNot(contains('合計')));
    expect(sent()['content'], contains('全聯福利中心'));
  });

  testWidgets('隱藏金額時，預覽和看不懂的列都不露出數字，報讀也一樣', (tester) async {
    await tester.runAsync(() => setAmountsHidden(true));
    final semantics = tester.ensureSemantics();
    await openPage(tester, _bank);
    await choose(tester, '$statementCsv合計,,"3,320","52,000",\n');
    expect(has('52,000'), findsNothing);
    expect(has('3,320'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('52,000|3,320|3,000')), findsNothing);
    semantics.dispose();
  });

  testWidgets('Big5 的檔案讀得到中文；有讀不出來的字會提醒', (tester) async {
    // 「日期,說明,金額」「2026/12/01,早餐,-65」的 cp950 位元組。
    final head = [
      0xA4, 0xE9, 0xB4, 0xC1, 0x2C, 0xBB, 0xA1, 0xA9, 0xFA, 0x2C, //
      0xAA, 0xF7, 0xC3, 0x42, 0x0A,
    ];
    final row = [
      ...ascii.encode('2026/12/01,'),
      0xA6, 0xAD, 0xC0, 0x5C, //
      ...ascii.encode(',-65\n'),
    ];
    await openPage(tester, _bank);
    await choose(tester, '', bytes: [...head, ...row]);
    expect(find.text('早餐'), findsOneWidget);
    expect(find.text('−65'), findsOneWidget);
    expect(has('個字讀不出來'), findsNothing);
    await choose(
      tester,
      '',
      button: '換一個',
      bytes: [...head, ...ascii.encode('2026/12/01,'), 0xFF, 0x2C, 0x35, 0x0A],
    );
    expect(has('讀不出來'), findsOneWidget);
  });

  test('大檔案在背景讀，讀的時候畫面沒有停住', () async {
    final rows = List.filled(60000, '2026/12/01,-1234,便利商店 信義門市\n').join();
    pickNext('大.csv', '日期,金額,摘要\n$rows');
    final draft = StatementImport(
      refs: RefsSource(),
      formats: FormatsSource(),
      history: HistorySource(),
    );
    addTearDown(draft.dispose);
    var frames = 0;
    final clock = Timer.periodic(
      const Duration(milliseconds: 4),
      (_) => frames++,
    );
    var locked = false;
    draft.addListener(() => locked |= draft.reading && draft.blocked);
    await draft.pick();
    clock.cancel();
    expect(frames, greaterThan(3));
    expect(locked, isTrue);
    expect(draft.reading, isFalse);
    expect(draft.good, hasLength(60000));
    expect(draft.tooMany, isTrue);
  });

  test('帳戶還在讀的時候先不能比對，才不會說「選擇帳戶」又顯示已經選好', () async {
    pickNext('明細.csv', statementCsv);
    final refs = RefsSource();
    final draft = StatementImport(
      refs: refs,
      formats: FormatsSource(),
      history: HistorySource(),
      accountId: 'bank',
    );
    addTearDown(draft.dispose);
    await draft.pick();
    expect(draft.blocked, isTrue);
    await refs.load();
    expect(draft.accountId, 'bank');
    expect(draft.blocked, isFalse);
    expect(draft.problem, isNull);
  });

  test('Big5 的檔案沒有超過 10 MB，換成 UTF-8 超過時先擋，不送出', () async {
    // 「日」的 Big5 是兩個位元組，UTF-8 是三個。
    final row = [
      ...ascii.encode('2026/12/01,-5,'),
      for (var i = 0; i < 180; i++) ...[0xA4, 0xE9],
      0x0A,
    ];
    final exchange = pickNext(
      '大.csv',
      '',
      bytes: [
        // 日期,金額,摘要
        0xA4, 0xE9, 0xB4, 0xC1, 0x2C, 0xAA, 0xF7, 0xC3, 0x42, 0x2C, //
        0xBA, 0x4B, 0xAD, 0x6E, 0x0A,
        for (var i = 0; i < 19000; i++) ...row,
      ],
    );
    expect(exchange.next!.size, lessThan(10 * 1024 * 1024));
    final draft = StatementImport(
      refs: RefsSource(),
      formats: FormatsSource(),
      history: HistorySource(),
      accountId: StatementImport.all,
    );
    addTearDown(draft.dispose);
    await draft.pick();
    expect(draft.good, hasLength(19000));
    expect(await draft.compare(), isNull);
    expect(draft.problem!.text, contains('送出時有 10.1 MB，一次最多 10 MB'));
    expect(draft.busy, isFalse);
    expect(server.requests, isEmpty);
  });

  testWidgets('超過兩萬筆：說有幾筆、怎麼辦，不能送出', (tester) async {
    await openPage(tester, _bank);
    // 每一列都很短，檔案小到不會在背景讀，測試的假時間才等得到。
    String many(int count) =>
        '日期,金額\n${List.filled(count, '20261201,1').join('\n')}';
    await choose(tester, many(20001));
    expect(has('這份明細有 20,001 筆，一次最多比對 20,000 筆'), findsOneWidget);
    expect(enabled(tester, '開始比對'), isFalse);
    await choose(tester, many(20000), button: '換一個');
    expect(has('一次最多比對'), findsNothing);
    expect(enabled(tester, '開始比對'), isTrue);
  });

  testWidgets('太大、空的、讀不到都說原因，原本選好的檔案留著', (tester) async {
    await openPage(tester, _bank);
    await choose(tester, statementCsv);

    final exchange = pickNext('大.csv', 'a');
    exchange.next = PickedFile(
      file: exchange.next!.file,
      name: '大.csv',
      size: 10 * 1024 * 1024 + 1,
    );
    await press(tester, '換一個');
    expect(find.text('這個檔案超過 10 MB。下載短一點的期間再試一次。'), findsOneWidget);
    expect(find.text('玉山銀行_202612.csv'), findsOneWidget);

    await choose(tester, ' \n', name: '空.csv', button: '換一個');
    expect(find.text('這個檔案是空的。回網路銀行重新下載一次。'), findsOneWidget);

    exchange.next = PickedFile(
      file: File('${exchange.next!.file.path}.gone'),
      name: '不見.csv',
      size: 3,
    );
    FileExchange.instance = exchange;
    await press(tester, '換一個');
    expect(has('這個檔案讀不到。'), findsOneWidget);
    expect(find.text('讀到 3 筆'), findsOneWidget);

    // 自己取消，什麼都不變。
    exchange.next = null;
    await press(tester, '換一個');
    expect(find.text('讀到 3 筆'), findsOneWidget);
  });

  testWidgets('OFX 直接送原檔，不用設定欄位', (tester) async {
    await openPage(tester, _bank);
    await choose(tester, 'OFXHEADER:100\n<OFX></OFX>', name: 'bank.QFX');
    expect(has('格式是固定的'), findsOneWidget);
    expect(find.text('檔案格式'), findsNothing);
    await compare(tester);
    expect(sent()['format'], 'ofx');
    expect(sent()['content'], 'OFXHEADER:100\n<OFX></OFX>');
    expect(sent().containsKey('profile'), isFalse);
  });

  group('沒收到回應', () {
    testWidgets('其實比對好了：找到新的那一次，直接打開，不送第二次', (tester) async {
      server
        ..addSession()
        ..lost.add(_import);
      await openPage(tester, _bank);
      await choose(tester, statementCsv);
      await compare(tester);
      expect(find.text('帳上比銀行多 875 元'), findsOneWidget);
      expect(server.to('/api/reconciliation/import', 'POST'), hasLength(1));
      expect(server.sessions, hasLength(2));
    });

    testWidgets('新出現的是同名、別的帳戶：不認成這次的，說不確定', (tester) async {
      server.refused[_import] = (504, {'error': 'gateway'});
      await openPage(tester, _bank);
      await choose(tester, statementCsv);
      // 等的時候，別的裝置用同名的檔案對了信用卡。
      await tester.tap(find.text('開始比對'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(server.to('/api/reconciliation/import', 'POST'), hasLength(1));
      server.addSession(accountId: 'card');
      await tester.pump(const Duration(seconds: 4));
      await settle(tester);
      expect(has('沒收到回應，不確定有沒有比對完成。'), findsOneWidget);
      expect(find.text('對帳結果'), findsNothing);
      // 檔案和格式都還在，歷次對帳也重讀過。
      expect(find.text('讀到 3 筆'), findsOneWidget);
      expect(find.text('5 筆差異'), findsOneWidget);
      expect(enabled(tester, '開始比對'), isTrue);
    });

    testWidgets('回應不是看得懂的內容，也算不確定', (tester) async {
      server.refused[_import] = (200, 'ok');
      await openPage(tester, _bank);
      await choose(tester, statementCsv);
      await compare(tester);
      expect(has('不確定有沒有比對完成'), findsOneWidget);
    });
  });

  testWidgets('伺服器說明了原因就照著說，內容留著', (tester) async {
    server.refused[_import] = (422, {'error': '第 6 列的日期看不懂'});
    await openPage(tester, _bank);
    await choose(tester, statementCsv);
    await compare(tester);
    expect(has('第 6 列的日期看不懂'), findsOneWidget);
    expect(find.text('讀到 3 筆'), findsOneWidget);
  });

  testWidgets('伺服器看不懂的每一列都列出來，列數是檔案裡的', (tester) async {
    server.refused[_import] = (
      400,
      {
        'error': '有 2 列無法解析',
        'errors': [
          {'line': 4, 'reason': '日期無法解析：abc'},
          {'reason': '金額是空的'},
        ],
      },
    );
    await openPage(tester, _bank);
    await choose(tester, statementCsv);
    await compare(tester);
    expect(has('有 2 列無法解析'), findsOneWidget);
    expect(has('第 4 列：日期無法解析：abc'), findsOneWidget);
    expect(has('第 ? 列：金額是空的'), findsOneWidget);
  });

  testWidgets('手機沒有空間時照實說，不說檔案讀不到', (tester) async {
    await openPage(tester, _bank);
    final before = FileExchange.instance;
    FileExchange.instance = _FullPhone();
    addTearDown(() => FileExchange.instance = before);
    await press(tester, '選擇檔案');
    expect(find.text('手機沒有空間了'), findsOneWidget);
  });

  testWidgets('比對中鎖住，不能換檔案、不會送兩次', (tester) async {
    server.slow[_import] = const Duration(seconds: 20);
    await openPage(tester, _bank);
    await choose(tester, statementCsv);
    await press(tester, '開始比對');
    expect(has('正在比對…可以離開這一頁'), findsOneWidget);
    await tester.tap(find.text('換一個'), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 25));
    await settle(tester);
    expect(server.to('/api/reconciliation/import', 'POST'), hasLength(1));
    expect(find.text('對帳結果'), findsOneWidget);
  });

  testWidgets('比對到一半換帳本：送到原本那本，新的帳本不會跳出結果', (tester) async {
    server.slow[_import] = const Duration(seconds: 5);
    await openPage(tester, _bank);
    await choose(tester, statementCsv);
    final before = ApiClient.instance.activeLedgerId;
    await press(tester, '開始比對');
    await tester.runAsync(() => ApiClient.instance.setActiveLedgerId('other'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
    expect(find.text('對帳結果'), findsNothing);
    expect(find.text('選擇檔案'), findsOneWidget);
    final request = server.to('/api/reconciliation/import', 'POST').single;
    expect(request.headers[ApiClient.ledgerHeader] ?? '', before);
  });

  testWidgets('離線：說還沒送出，內容留著', (tester) async {
    await openPage(tester, _bank);
    await choose(tester, statementCsv);
    ConnectivityService.instance.isOnline.value = false;
    await press(tester, '開始比對');
    expect(has('現在沒有網路，還沒有送出。'), findsOneWidget);
    expect(server.to('/api/reconciliation/import', 'POST'), isEmpty);
    expect(find.text('讀到 3 筆'), findsOneWidget);
  });

  testWidgets('帳戶讀不到時說明，重試就好', (tester) async {
    server.broken.add('/api/accounts');
    await openPage(tester, _bank);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.text('帳戶清單讀不到，所以還不能開始比對。'), findsOneWidget);
    server.broken.clear();
    await press(tester, '再試一次');
    expect(find.text('玉山銀行'), findsOneWidget);
  });

  testWidgets('只能查看的人看不到匯入，看得到歷次對帳', (tester) async {
    server
      ..ledgers = [
        {'id': 'family', 'name': '一家人', 'role': 'viewer'},
      ]
      ..addSession();
    await tester.runAsync(
      () => ApiClient.instance.setActiveLedgerId('family', readOnly: true),
    );
    await openPage(tester, _bank);
    expect(has('你在這本帳本只能查看'), findsOneWidget);
    expect(find.text('開始比對'), findsNothing);
    expect(server.to('/api/reconciliation/profiles'), isEmpty);
    await press(tester, '玉山銀行_202612.csv');
    expect(find.text('帳上比銀行多 875 元'), findsOneWidget);
    expect(find.text('看這一筆'), findsNWidgets(2));
    for (final label in ['去改這一筆', '補記這一筆', '標示沒問題', '完成對帳']) {
      expect(find.text(label), findsNothing);
    }
  });

  testWidgets('還沒更新的伺服器：說要先更新，不說壞掉', (tester) async {
    ApiClient.testClientFactory = () => MockClient((request) async {
      if (request.url.path.startsWith('/api/reconciliation')) return page404();
      return server.handle(http.Request(request.method, request.url));
    });
    await openPage(tester, _bank);
    expect(has('更新'), findsWidgets);
  });
}
