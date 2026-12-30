// 匯出、個人資料包、管理員那一區，和從別的畫面打開再回去。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/ledger_screen.dart' show LedgerOption;
import 'package:assetpilot/screens/settings/ledger_end.dart';
import 'package:assetpilot/screens/transfer/site_backup.dart';
import 'package:assetpilot/screens/transfer/transfer_screen.dart';
import 'package:assetpilot/ui/preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'fixture.dart';

void main() {
  late TransferServer server;
  final api = ApiClient.instance;

  Future<void> open(WidgetTester tester) async {
    await openPage(tester, const TransferScreen());
    await settleFiles(tester);
  }

  Finder exportOf(String name) => find.bySemanticsLabel('匯出 CSV：$name');

  setUp(() async {
    server = TransferServer();
    await server.install();
    await api.init();
  });

  testWidgets('五種資料都能匯出，檔名照伺服器', (tester) async {
    await open(tester);
    for (final (name, path) in [
      ('交易記錄', 'transactions'),
      ('帳戶', 'accounts'),
      ('分類', 'categories'),
      ('股票交易', 'stock-transactions'),
      ('股利紀錄', 'stock-dividends'),
    ]) {
      await pressFiles(tester, exportOf(name));
      expect(server.downloads.last.url.path, '/api/$path/export');
      expect(server.downloads.last.url.query, '');
      expect(server.files.saved.last.name, '$path-20261224.csv');
      expect(find.text('匯出了「$name」，檔案在你剛才選的位置。'), findsOneWidget);
    }
  });

  testWidgets('期間只用在有日期的資料，選反了不能匯出，可以清除', (tester) async {
    await open(tester);
    await press(tester, '匯出起始日');
    await press(tester, find.text('不限').first);
    await press(tester, '今天');
    expect(find.text('2026/12/24'), findsOneWidget);
    await press(tester, find.text('不限'));
    await press(tester, '昨天');
    expect(find.text('結束日要在起始日之後。'), findsOneWidget);
    expect(enabled(tester, '匯出 CSV'), isFalse);
    await press(tester, find.byTooltip('清除匯出結束日'));
    expect(find.text('只有上面選的期間'), findsNWidgets(3));
    await press(tester, 'CSV（.csv）');
    await press(tester, 'Excel（.xlsx）');
    await pressFiles(tester, find.bySemanticsLabel('匯出 Excel：股票交易'));
    expect(server.downloads.last.url.query, 'dateFrom=2026-12-24&format=xlsx');
    expect(server.files.saved.last.name, 'stock-transactions-20261224.xlsx');
    await pressFiles(tester, find.bySemanticsLabel('匯出 Excel：帳戶'));
    expect(server.downloads.last.url.query, 'format=xlsx');
  });

  testWidgets('匯出目前這本帳本的，換帳本後不顯示上一本的結果；取消存檔不說好了', (tester) async {
    await api.setActiveLedgerId('home');
    await open(tester);
    await pressFiles(tester, exportOf('分類'));
    expect(server.downloads.last.ledger, 'home');
    expect(has('匯出了「分類」'), findsOneWidget);
    await api.setActiveLedgerId(personalLedger);
    await settleFiles(tester);
    expect(has('匯出了「分類」'), findsNothing);
    server.files.saves = false;
    await pressFiles(tester, exportOf('分類'));
    expect(server.downloads.last.ledger, personalLedger);
    expect(has('匯出了'), findsNothing);
  });

  testWidgets('匯出失敗要說；隱藏金額時提醒檔案裡是真的金額', (tester) async {
    addTearDown(() => amountsHidden.value ? setAmountsHidden(false) : null);
    await open(tester);
    expect(has('匯出的檔案一律是真正的金額'), findsOneWidget);
    await setAmountsHidden(true);
    await settle(tester);
    expect(has('你現在隱藏了金額'), findsOneWidget);
    server.down = true;
    await pressFiles(tester, exportOf('帳戶'));
    await tester.pump(const Duration(seconds: 3));
    await settleFiles(tester);
    expect(find.text('「帳戶」沒有匯出。確認網路後再試一次。'), findsOneWidget);
    expect(server.files.saved, isEmpty);
  });

  testWidgets('資料包：下載自己的，補回以前先問', (tester) async {
    // 用共用帳本時，資料包還是自己的。
    await api.setActiveLedgerId('home');
    await open(tester);
    await pressFiles(tester, '下載我的資料');
    expect(server.downloads.last.url.path, '/api/account/data-bundle');
    expect(server.downloads.last.url.query, '');
    expect(server.downloads.last.ledger, '');
    expect(server.files.saved.last.name, 'assetpilot-backup-u1-1.zip');
    expect(has('檔案沒有加密'), findsOneWidget);

    server.willPick([1, 2, 3], name: '備份.zip');
    await press(tester, '從檔案補回');
    expect(find.text('用這個檔案補回資料？'), findsOneWidget);
    expect(has('「備份.zip」裡有'), findsOneWidget);
    await press(tester, '取消');
    expect(server.bundles, isEmpty);
    server.willPick([1, 2, 3], name: '備份.zip');
    await press(tester, '從檔案補回');
    await pressFiles(tester, '補回資料');
    expect(server.bundles.single, [1, 2, 3]);
    expect(find.text('還原完成：新增 3 筆、略過 2 筆已存在資料、還原圖片 1 張'), findsOneWidget);
  });

  testWidgets('資料包補回：照片沒補齊、被拒絕、檔案不對都要說', (tester) async {
    await open(tester);
    Future<void> restore() async {
      server.willPick([1, 2, 3], name: '備份.zip');
      await press(tester, '從檔案補回');
      await pressFiles(tester, '補回資料');
    }

    server.bundleAnswer = (_) async =>
        reply({'ok': true, 'message': '還原完成', 'attachmentsFailed': 2});
    await restore();
    expect(has('有 2 張照片沒有補回'), findsOneWidget);
    server.bundleAnswer = (_) async =>
        reply({'error': '這不是 AssetPilot 完整備份檔'}, 400);
    await restore();
    expect(find.text('這不是 AssetPilot 完整備份檔'), findsOneWidget);
    expect(has('張照片沒有補回'), findsNothing);

    server.willPick([1], name: '照片.jpg');
    await press(tester, '從檔案補回');
    expect(has('這不是資料包'), findsOneWidget);
    expect(server.bundles, hasLength(2));
  });

  testWidgets('下載的資料包少了照片：存好了也要說', (tester) async {
    server.missingPhotos = 3;
    await open(tester);
    await pressFiles(tester, '下載我的資料');
    expect(has('檔案沒有加密'), findsOneWidget);
    expect(has('有 3 張照片暫時讀不到，沒有放進備份檔'), findsOneWidget);
    server.missingPhotos = 0;
    await pressFiles(tester, '下載我的資料');
    expect(has('張照片暫時讀不到'), findsNothing);
  });

  testWidgets('資料包沒有傳完就斷線：直接說什麼都沒有補回，不用一直查', (tester) async {
    await open(tester);
    for (final cutAt in [0, 1]) {
      server.bundleCutAt = cutAt;
      // 一次只讀 64 KB，第二份還沒讀就斷線了。
      server.willPick(List.filled(200 * 1024, 7), name: '備份.zip');
      await press(tester, '從檔案補回');
      await pressFiles(tester, '補回資料');
      expect(has('檔案還沒傳完就斷線了'), findsOneWidget, reason: '$cutAt');
      await press(tester, find.text('下載我的資料'));
      await settleFiles(tester);
      expect(has('檔案還沒傳完就斷線了'), findsNothing);
    }
  });

  testWidgets('中間的機器說資料包太大：說的是檔案，不是金額和分類', (tester) async {
    await open(tester);
    server.bundleAnswer = (_) async => http.Response('<html>413</html>', 413);
    server.willPick([1, 2, 3], name: '備份.zip');
    await press(tester, '從檔案補回');
    await pressFiles(tester, '補回資料');
    expect(has('檔案超過上傳限制。補回資料的檔案上限為 200 MB。'), findsOneWidget);
  });

  testWidgets('資料包補好了但回應不見：從操作紀錄查出筆數', (tester) async {
    await open(tester);
    server.bundleAnswer = (bytes) async {
      server.record(
        'restore_data_bundle',
        metadata: {'byteSize': bytes.length, 'imported': 5, 'skipped': 1},
      );
      return http.Response('<html>', 504);
    };
    server.willPick([1, 2, 3], name: '備份.zip');
    await press(tester, '從檔案補回');
    await pressFiles(tester, '補回資料');
    expect(find.text('補好了：新增 5 筆，略過 1 筆已經有的。'), findsOneWidget);
    expect(server.bundles, hasLength(1));
  });

  testWidgets('整站備份只給管理員，唯讀的管理員不能改', (tester) async {
    await open(tester);
    expect(find.byType(SiteBackup), findsNothing);
    for (final full in [true, false]) {
      server.beAdmin(superAdmin: full);
      await open(tester);
      expect(find.text('管理服務備份'), findsOneWidget);
      expect(
        tester.widget<SiteBackup>(find.byType(SiteBackup)).canChange,
        full,
      );
    }
  });

  testWidgets('刪除共用帳本前先匯出：匯出的是要刪的那本，回去時打好的名稱還在', (tester) async {
    // 現在用的是個人帳本，要刪的是「我們家」。
    await openPage(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => askDeleteLedger(
              context,
              ledger: LedgerOption.fromJson(ledgerRow('home', '我們家')),
              active: false,
              onUnsure: () {},
            ),
            child: const Text('打開'),
          ),
        ),
      ),
    );
    await press(tester, '打開');
    await tester.enterText(find.byType(TextField), '我們');
    await press(tester, '先匯出一份');
    await settleFiles(tester);
    expect(find.text('這裡匯出的是「我們家」。'), findsOneWidget);
    expect(find.text('選擇 CSV 檔案'), findsNothing);
    await pressFiles(tester, exportOf('交易記錄'));
    expect(server.downloads.last.ledger, 'home');
    await pressFiles(tester, '下載整本帳本');
    expect(server.downloads.last.url.query, 'ledgerId=home');
    Navigator.of(tester.element(find.byType(TransferScreen))).pop();
    await settle(tester);
    expect(find.text('我們'), findsOneWidget);
    expect(find.text('先匯出一份'), findsOneWidget);
  });

  testWidgets('同一個位置換成只匯出一本時，不會沿用個人的', (tester) async {
    Future<void> show(String? id) =>
        tester.pumpWidget(MaterialApp(home: TransferScreen(ledgerId: id)));
    await openPage(tester, const SizedBox());
    await show(null);
    await settleFiles(tester);
    await show('home');
    await settleFiles(tester);
    await pressFiles(tester, '下載整本帳本');
    expect(server.downloads.last.url.query, 'ledgerId=home');
  });

  testWidgets('報讀軟體按得到每個按鈕，按的範圍夠大', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }

    await check();
    await press(tester, '檔案可以有哪些欄位');
    expect(has('日期（必填）、類型（必填）、金額（必填）'), findsOneWidget);
    server.willPick('交易日,花費金額\r\n2026/1/2,120\r\n');
    await pressFiles(tester, '選擇 CSV 檔案');
    await check();
    await press(tester, '欄位對應');
    await check();
    handle.dispose();
  });

  testWidgets('看不出權限時說讀不到，匯入匯出照常', (tester) async {
    server.refused['GET /api/auth/me'] = (500, {'error': '內部錯誤'});
    await open(tester);
    expect(find.text('再試一次'), findsOneWidget);
    expect(enabled(tester, '選擇 CSV 檔案'), isTrue);
    await press(tester, '再試一次');
    expect(find.text('再試一次'), findsNothing);
  });
}
