// 匯出目前篩選的結果。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/platform/exchange_folder.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/screens/transactions/tx_csv.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'tx_fixture.dart';
import 'tx_tools_kit.dart';

void main() {
  setUp(() {
    exchange = FakeFileExchange();
    ExchangeFolder.forget();
    FileExchange.instance = exchange;
    addTearDown(() => FileExchange.instance = PhoneFileExchange());
  });

  test('匯出的內容和網頁一字不差', () {
    final cases = jsonDecode(
      File('../shared/design/transactions-csv-cases.json').readAsStringSync(),
    ) as Json;
    final meta = cases['meta'] as Json;
    final text = txCsvLines(
      [for (final row in cases['rows'] as List) TxCsvRow.fromJson(row as Map)],
      accounts: [
        for (final item in meta['accounts'] as List)
          Account.fromJson(item as Json),
      ],
      categories: [
        for (final item in meta['categories'] as List)
          Category.fromJson(item as Json),
      ],
    ).join();
    expect(text, cases['csv']);
    // 伺服器把整數寫成 629.0 時，也和網頁的數字寫法相同。
    final line = txCsvLines(
      [
        TxCsvRow.fromJson({'amount': 629.0, 'originalAmount': 1e21}),
      ],
      accounts: const [],
      categories: const [],
    ).last;
    expect(line, startsWith(',,,629,TWD,1e+21,1,629,0,'));
  });

  testWidgets('匯出：條件一起用，轉帳兩邊都在，檔名與內容和網頁相同', (tester) async {
    final server = TxServer();
    await show(tester, server);
    await ApiClient.instance.setActiveLedgerId('personal:fixture');
    await setAmountsHidden(true); // 隱藏金額只管畫面，檔案照樣寫
    addTearDown(() => setAmountsHidden(false));
    await sortBy(tester, '金額由小到大');
    await export(tester);
    final (:name, :mime, bytes: _) = exchange.saved.single;
    expect(name, 'transactions-2026-12-24.csv');
    expect(mime, 'text/csv');
    expect(find.text('匯出好了'), findsOneWidget);
    expect(exportReads(server).single, {
      'sort': 'amount_asc',
      'dateFrom': '2026-12-01',
      'dateTo': '2026-12-31',
      'limit': '500',
      'page': '1',
    });
    expect(exchange.saved.single.bytes.take(3), [0xEF, 0xBB, 0xBF]);
    final lines = savedText.split('\r\n');
    expect(lines, hasLength(1 + 13 + 1));
    expect(lines[1], '2026-12-24,支出,交通 > 捷運,54,TWD,54,1,54,0,行動支付,,否,[],捷運,');
    expect(
      lines,
      contains('2026-12-23,轉出,,20000,TWD,20000,1,20000,0,薪轉戶,現金回饋卡,否,[],,'),
    );
    expect(
      lines,
      contains('2026-12-23,轉入,,20000,TWD,20000,1,20000,0,現金回饋卡,薪轉戶,否,[],,'),
    );
    expect(
      lines,
      contains('2026-12-21,支出,,88,TWD,88,1,88,0,現金回饋卡,,否,[],國外刷卡手續費,JPY 28000'),
    );
  });

  testWidgets('匯出：沒有交易時不能按，檢視者可以匯出，選取中先不給按', (tester) async {
    bool enabled() => tester.widget<TextButton>(button('匯出')).enabled;
    final server = TxServer();
    await show(tester, server, readOnly: true);
    expect(button('選取'), findsNothing);
    expect(enabled(), isTrue);
    await export(tester);
    expect(savedNotes, hasLength(13));

    server.rows = [];
    await show(tester, server, page: const TransactionsScreen());
    await tester.pumpWidget(const SizedBox());
    await show(
      tester,
      server,
      page: const TransactionsScreen(initialFilter: TxFilter(accountId: 'x')),
    );
    expect(enabled(), isFalse);

    server.rows = TxServer.sample();
    await tester.pumpWidget(const SizedBox());
    await show(tester, server);
    await tester.longPress(find.text('便當'));
    await tester.pumpAndSettle();
    expect(enabled(), isFalse);
  });

  testWidgets('匯出很多筆：分頁讀完、看得到進度，畫面上沒載入的也在', (tester) async {
    final server = TxServer(rows: many(1203));
    await show(tester, server, size: const Size(400, 850));
    final gate = Completer<void>();
    final quick = ApiClient.testClientFactory!;
    ApiClient.testClientFactory = () => MockClient((request) async {
      final query = request.url.queryParameters;
      if (query['limit'] == '500' && query['page'] == '3') await gate.future;
      return http.Response.fromStream(
        await quick().send(http.Request(request.method, request.url)),
      );
    });
    await tester.tap(button('匯出'));
    await work(tester);
    await work(tester, sees('已讀取 1,000 筆，共 1,203 筆'));
    expect(find.text('正在匯出'), findsOneWidget);
    expect(find.text('已讀取 1,000 筆，共 1,203 筆'), findsOneWidget);
    // 點到旁邊不算取消。
    await tester.tapAt(const Offset(200, 60));
    await work(tester);
    expect(find.text('正在匯出'), findsOneWidget);
    expect(exchange.saved, isEmpty);
    gate.complete();
    await work(tester, saved);
    expect(find.text('正在匯出'), findsNothing);
    expect(savedNotes, [for (var i = 0; i < 1203; i++) '第$i筆']);
    expect(exportReads(server).map((q) => q['page']), ['1', '2', '3']);
  });

  for (final (name, stop, said)
      in <(String, Future<void> Function(WidgetTester), String?)>[
        ('按取消', (tester) => tester.tap(button('取消')), null),
        ('按返回', (tester) => tester.binding.handlePopRoute(), null),
        (
          '換了帳本',
          (_) => ApiClient.instance.setActiveLedgerId('club'),
          '條件或帳本換了，這次沒有匯出',
        ),
      ]) {
    testWidgets('匯出到一半$name：不等回應就收起來，不交出檔案', (tester) async {
      final server = TxServer(rows: many(1203));
      await show(tester, server, size: const Size(400, 850));
      final gate = Completer<void>();
      final quick = ApiClient.testClientFactory!;
      ApiClient.testClientFactory = () => MockClient((request) async {
        final query = request.url.queryParameters;
        if (query['limit'] == '500' && query['page'] == '2') await gate.future;
        return http.Response.fromStream(
          await quick().send(http.Request(request.method, request.url)),
        );
      });
      await tester.tap(button('匯出'));
      await work(tester);
      expect(find.text('正在匯出'), findsOneWidget);
      await stop(tester);
      await work(tester);
      expect(find.text('正在匯出'), findsNothing);
      expect(find.byType(TransactionsScreen), findsOneWidget);
      expect(tester.widget<TextButton>(button('匯出')).enabled, isTrue);
      expect(
        find.text('條件或帳本換了，這次沒有匯出'),
        said == null ? findsNothing : findsOneWidget,
      );
      gate.complete();
      await work(tester);
      expect(exchange.saved, isEmpty);
      expect(exportReads(server).map((q) => q['page']), ['1', '2']);
    });
  }

  testWidgets('匯出到一半換了條件：不會交出舊條件的內容', (tester) async {
    final server = TxServer();
    await show(tester, server);
    final gate = Completer<void>();
    final quick = ApiClient.testClientFactory!;
    ApiClient.testClientFactory = () => MockClient((request) async {
      if (request.url.queryParameters['limit'] == '500') await gate.future;
      return http.Response.fromStream(
        await quick().send(http.Request(request.method, request.url)),
      );
    });
    await tester.tap(button('匯出'));
    await tester.pump();
    await tester.tap(chip('帳戶'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('行動支付').last);
    await work(tester);
    expect(find.text('條件或帳本換了，這次沒有匯出'), findsOneWidget);
    gate.complete();
    await work(tester);
    expect(exchange.saved, isEmpty);
    await export(tester);
    expect(savedNotes, ['捷運', '手搖飲', '轉角咖啡']);
  });

  testWidgets('讀到一半有人刪帳：從頭再讀，不漏也不重複', (tester) async {
    final server = TxServer(rows: many(1100));
    await show(tester, server, size: const Size(400, 850));
    var changed = false;
    server.override = (request) {
      final query = request.url.queryParameters;
      if (!changed && query['limit'] == '500' && query['page'] == '2') {
        changed = true;
        server.rows = server.rows.sublist(1); // 後面每一筆都往前移
      }
      return null;
    };
    await export(tester);
    expect(savedNotes, [for (var i = 1; i < 1100; i++) '第$i筆']);
  });

  testWidgets('一直有人在改時最多讀三次，重複的只留一筆', (tester) async {
    final server = TxServer(rows: many(600));
    await show(tester, server, size: const Size(400, 850));
    var added = 0;
    server.override = (request) {
      final query = request.url.queryParameters;
      if (query['limit'] == '500' && query['page'] == '2') {
        server.rows = [
          tx('new${added++}', '2026-12-24', 1, 'lunch', 'card', '新$added'),
          ...server.rows,
        ];
      }
      return null;
    };
    await export(tester);
    expect(added, 3);
    expect(savedNotes.toSet(), hasLength(savedNotes.length));
    expect(savedNotes, containsAll([for (var i = 0; i < 600; i++) '第$i筆']));
  });

  for (final (name, answer, said)
      in <(String, http.Response? Function(), String)>[
        ('連不上', () => throw const SocketException('x'), '連不上伺服器，請確認網路後再試一次。'),
        ('伺服器出錯', () => reply({'error': 'x'}, 500), '暫時不能匯出，等一下再試一次。紀錄都還在。'),
        ('收到別的網頁', () => http.Response('<html>', 200), '暫時不能匯出，等一下再試一次。紀錄都還在。'),
        ('伺服器說明原因', () => reply({'error': '標籤不存在'}, 400), '標籤不存在'),
      ]) {
    testWidgets('匯出時$name：說清楚沒有匯出，不留檔案', (tester) async {
      final server = TxServer();
      await show(tester, server);
      server.override = (request) =>
          request.url.queryParameters['limit'] == '500' ? answer() : null;
      await tester.tap(button('匯出'));
      await tester.pump(const Duration(seconds: 3)); // 讀取會自己再試一次
      await work(tester);
      expect(find.text(said), findsOneWidget);
      expect(find.text('便當'), findsOneWidget, reason: '清單留著');
      expect(exchange.saved, isEmpty);
      expect(tester.widget<TextButton>(button('匯出')).enabled, isTrue);
    });
  }

  testWidgets('帳戶名稱讀不到時不匯出，少了名稱的檔案不能用', (tester) async {
    final server = TxServer();
    await show(tester, server);
    server.override = (request) =>
        request.url.path == '/api/accounts' ? reply({'error': 'x'}, 500) : null;
    await tester.tap(button('匯出'));
    await work(tester);
    expect(exchange.saved, isEmpty);
    expect(find.text('暫時不能匯出，等一下再試一次。紀錄都還在。'), findsOneWidget);
  });

  testWidgets('離開頁面後才做好的檔案要刪掉，不跳出存檔', (tester) async {
    // 自己的資料夾，同時跑的別份測試不會影響。
    final temp = Directory.systemTemp.createTempSync('export');
    addTearDown(() => temp.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => temp.path,
    );
    final folder = Directory('${temp.path}/file_exchange');
    int left() => folder.existsSync() ? folder.listSync().length : 0;
    final before = left();
    final server = TxServer();
    await show(tester, server);
    final gate = Completer<void>();
    final quick = ApiClient.testClientFactory!;
    ApiClient.testClientFactory = () => MockClient((request) async {
      final reply = await http.Response.fromStream(
        await quick().send(http.Request(request.method, request.url)),
      );
      if (request.url.path == '/api/categories') await gate.future;
      return reply;
    });
    await tester.tap(button('匯出'));
    await work(tester);
    await tester.pumpWidget(const SizedBox());
    gate.complete();
    await work(tester);
    expect(exchange.saved, isEmpty);
    expect(left(), before);
  });
}
