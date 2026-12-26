// 標籤：清單、新增修改、刪除、統計、唯讀、離線，和交易頁選標籤的面板。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/about/credits_screen.dart';
import 'package:assetpilot/screens/about/legal_screen.dart';
import 'package:assetpilot/screens/tags/tag_model.dart';
import 'package:assetpilot/screens/tags/tag_stats_source.dart';
import 'package:assetpilot/screens/tags/tags_screen.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:assetpilot/screens/transactions/tx_tag_sheet.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/steps.dart'
    show enabled, has, openPage, press, settle, type;
import 'tags_fixture.dart';

void main() {
  late TagsServer server;
  setUp(() async {
    server = TagsServer();
    await server.install();
  });

  Future<void> open(WidgetTester tester, {Size? size}) =>
      openPage(tester, const TagsScreen(), size: size ?? const Size(400, 6000));

  /// 連不上時讀取會隔兩秒自己再試一次。
  Future<void> wait(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
  }

  // ── 和網頁 tests/lib/tagsPage.test.ts 同一組例子 ────────────────

  Tag one(String id, String name) => Tag.fromJson({'id': id, 'name': name});

  test('全形、大小寫、多餘空白不同也算同名，和伺服器一樣', () {
    final tags = [one('a', 'Trip 東京')];
    expect(tagNameTaken(tags, id: '', name: ' ｔｒｉｐ　東京 '), isTrue);
    expect(tagNameTaken(tags, id: 'a', name: 'trip 東京'), isFalse);
    expect(tagNameTaken(tags, id: '', name: 'Trip 大阪'), isFalse);
    expect(tidyTagName('  Ａ  b '), 'A b');
  });

  test('沒選過顏色的標籤是灰色，不會變成深藍色', () {
    for (final color in ['#94A3B8', '', null]) {
      expect(categoryStyle(name: '', color: tagColor(color)).tone, 0);
    }
    expect(tagColor('#26567F'), '#26567f');
  });

  test('統計的條件只帶有設定的，只選一個標籤時沒有「全部都有」', () {
    const none = (from: null, to: null);
    final year = periodDays(TagPeriod.year, DateTime(2026, 12, 24));
    expect(statsQuery(none, ids: [], all: true), '');
    expect(
      statsQuery(year, ids: ['a'], all: true),
      'dateFrom=2026-01-01&dateTo=2026-12-31&tagIds=a&tagMode=any',
    );
    expect(
      statsQuery(none, ids: ['a', 'b'], all: true),
      'tagIds=a%2Cb&tagMode=all',
    );
  });

  test('期間的頭尾，跨年也對', () {
    String days(TagPeriod period, DateTime today) =>
        statsQuery(periodDays(period, today), ids: []);
    final january = DateTime(2027, 1, 31);
    expect(
      days(TagPeriod.month, january),
      'dateFrom=2027-01-01&dateTo=2027-01-31',
    );
    expect(
      days(TagPeriod.lastMonth, january),
      'dateFrom=2026-12-01&dateTo=2026-12-31',
    );
    expect(
      days(TagPeriod.threeMonths, january),
      'dateFrom=2026-11-01&dateTo=2027-01-31',
    );
    expect(days(TagPeriod.all, january), '');
  });

  test('月份由新到舊，月合計等於各分類相加，金額大的在前面', () {
    final months = tagMonths([
      (month: '2026-01', id: 'x', totals: const TagTotals(10, 0, 1)),
      (month: '2026-12', id: 'y', totals: const TagTotals(5, 0, 1)),
      (month: '2026-12', id: null, totals: const TagTotals(30, 7, 2)),
    ]);
    expect(
      [
        for (final m in months)
          (m.month, m.totals.expense, m.totals.income, m.totals.count),
      ],
      [('2026-12', 35, 7, 3), ('2026-01', 10, 0, 1)],
    );
    expect([for (final row in months.first.rows) row.id], [null, 'y']);
  });

  // ── 清單 ───────────────────────────────────────────────────

  testWidgets('筆數、沒用過的、停用的分開列；很多時可以搜尋', (tester) async {
    server.tags.add(tag('gift', '禮物'));
    await open(tester);
    expect(find.text('1,234 筆'), findsOneWidget);
    expect(find.text('還沒用過'), findsNWidgets(2));
    expect(find.text('已停用'), findsOneWidget);
    expect(find.text('記帳時選不到，以前貼的都還在。'), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: '沒幾個就不用搜尋');

    server.tags = [
      ...server.tags,
      for (var i = 0; i < 12; i++) tag('t$i', '專案 Ａ$i'),
    ];
    await open(tester);
    await tester.enterText(find.byType(TextField), 'a11');
    await tester.pump();
    expect(find.text('專案 Ａ11'), findsOneWidget);
    expect(find.text('可報帳'), findsNWidgets(2), reason: '只剩統計裡的');
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.text('找不到「zzz」'), findsOneWidget);
    await press(tester, '清除搜尋');
    expect(find.text('專案 Ａ3'), findsOneWidget);
  });

  testWidgets('一個都沒有時可以新增；都還沒用過就沒有統計', (tester) async {
    server.tags = [];
    await open(tester);
    expect(find.text('還沒有標籤'), findsOneWidget);
    expect(find.byTooltip('新增標籤'), findsNothing);
    await press(tester, '新增標籤');
    await type(tester, '名稱', '旅行');
    await press(tester, '存好');
    expect(find.text('旅行'), findsOneWidget);
    expect(find.text('標籤花了多少'), findsNothing);
    expect(server.to('GET /api/tags/stats'), isEmpty);
  });

  testWidgets('檢視者沒有新增，點了看貼了它的交易', (tester) async {
    await server.install(readOnly: true);
    await open(tester);
    expect(find.byTooltip('新增標籤'), findsNothing);
    await press(tester, find.text('日本旅行').first);
    final page = tester.widget<TransactionsScreen>(
      find.byType(TransactionsScreen),
    );
    expect(page.initialFilter?.tagIds, ['japan']);
    expect(page.initialFilter?.hasDates, isFalse);
    expect(server.writes, isEmpty);

    server.tags = [];
    await open(tester);
    expect(find.text('帳本的人新增之後，就會出現在這裡。'), findsOneWidget);
    expect(find.text('新增標籤'), findsNothing);
  });

  testWidgets('離線：第一次讀不到會說明，讀過的留著', (tester) async {
    server.down = true;
    await open(tester);
    await wait(tester);
    expect(find.text('再試一次'), findsOneWidget);
    server.down = false;
    await press(tester, '再試一次');
    expect(find.text('日本旅行'), findsWidgets);
    server.down = true;
    ledgerChanges.value++;
    await wait(tester);
    await wait(tester);
    expect(find.text('日本旅行'), findsWidgets);
    expect(find.text('這次沒有讀到，畫面是剛才的內容。'), findsOneWidget);
    server.down = false;
  });

  // ── 新增與修改 ─────────────────────────────────────────────

  testWidgets('新增：空的、太長、同名擋下；沒收到回應也不會變兩個', (tester) async {
    await open(tester);
    await press(tester, find.byTooltip('新增標籤'));
    expect(find.text('自動，依名稱'), findsNothing);
    expect(find.text('記帳時可以選'), findsNothing);
    await press(tester, '存好');
    expect(find.text('請輸入名稱'), findsOneWidget);
    await type(tester, '名稱', '😀' * 16);
    await press(tester, '存好');
    expect(find.text('最多 30 個字'), findsOneWidget);
    await type(tester, '名稱', '日本旅行 ');
    await press(tester, '存好');
    expect(find.text('已經有「日本旅行」了，換一個名稱'), findsOneWidget);
    expect(server.writes, isEmpty);

    await type(tester, '名稱', '寵物');
    await press(tester, find.bySemanticsLabel('莓紅色'));
    server.lost.add('POST /api/tags');
    await press(tester, '存好');
    final body = server.sent('POST /api/tags').single;
    expect(body['name'], '寵物');
    expect(body['color'], isNot('#808080'));
    expect(find.text('已新增「寵物」'), findsOneWidget);
    expect(server.tags.where((t) => t['name'] == '寵物'), hasLength(1));
  });

  testWidgets('新增：沒收到回應又連不上，內容留著，再試一次只有一個', (tester) async {
    await open(tester);
    await press(tester, find.byTooltip('新增標籤'));
    await type(tester, '名稱', '寵物');
    server.lost.add('POST /api/tags');
    // 送出之後就斷線，核對也做不到。
    server.meanwhile['POST /api/tags'] = () => server.down = true;
    await press(tester, '存好');
    await wait(tester);
    expect(find.text('寵物'), findsOneWidget);
    expect(find.text('已新增「寵物」'), findsNothing);
    server.down = false;
    await press(tester, '再試一次');
    expect(find.text('已新增「寵物」'), findsOneWidget);
    expect(server.to('POST /api/tags'), hasLength(1));
  });

  testWidgets('修改：只送有改的；沒存過顏色的改名不會變色', (tester) async {
    await open(tester);
    await press(tester, find.text('日本旅行').first);
    expect(find.text('有 24 筆交易貼了它'), findsOneWidget);
    await type(tester, '名稱', '東京旅行');
    await press(tester, '存好修改');
    expect(server.sent('PUT /api/tags/japan').single, {'name': '東京旅行'});
    expect(find.text('已改好「東京旅行」'), findsOneWidget);
    expect(find.text('東京旅行'), findsNWidgets(3), reason: '清單、選標籤、每個標籤');

    await press(tester, find.text('東京旅行').first);
    await press(tester, '記帳時可以選');
    server.lost.add('PUT /api/tags/japan');
    await press(tester, '存好修改');
    expect(server.sent('PUT /api/tags/japan').last, {'isActive': false});
    expect(find.text('已改好「東京旅行」'), findsWidgets);
  });

  testWidgets('修改：改成別人剛用掉的名稱、已經被刪掉，都說清楚，內容留著', (tester) async {
    await open(tester);
    await press(tester, find.text('家人').first);
    await type(tester, '名稱', '親戚');
    server.tags = [...server.tags, tag('x', '親戚')];
    await press(tester, '存好修改');
    expect(find.text('已經有「親戚」了，換一個名稱'), findsOneWidget);
    expect(find.text('親戚'), findsOneWidget);
    server.tags = [...server.tags.where((t) => t['id'] != 'family')];
    await press(tester, '再試一次');
    expect(find.text('這個標籤已經被刪掉了'), findsOneWidget);
  });

  testWidgets('修改：別的裝置剛改過，並排讓使用者選', (tester) async {
    await open(tester);
    await press(tester, find.text('家人').first);
    await type(tester, '名稱', '親戚');
    server.edit('family', {'name': '家裡', 'color': '#279584'});
    await press(tester, '存好修改');
    expect(find.text('兩邊的內容不一樣'), findsOneWidget);
    expect(find.text('家裡'), findsOneWidget);
    expect(find.text('藍綠色'), findsOneWidget);
    expect(server.writes, isEmpty);
    await press(tester, '用這裡填的存');
    expect(server.tags[1]['name'], '親戚');

    await press(tester, find.text('親戚').first);
    await type(tester, '名稱', '家族');
    server.edit('family', {'name': '長輩'});
    await press(tester, '存好修改');
    await press(tester, '改用那邊的');
    expect(find.text('長輩'), findsOneWidget);
    expect(find.text('兩邊的內容不一樣'), findsNothing);
  });

  testWidgets('改過沒存就離開會先問', (tester) async {
    await open(tester);
    await press(tester, find.text('家人').first);
    await type(tester, '名稱', '親戚');
    await press(tester, find.byIcon(ApIcons.x));
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  // ── 刪除 ───────────────────────────────────────────────────

  testWidgets('刪除：重新問有幾筆，寫清楚影響；沒收到回應會核對', (tester) async {
    await open(tester);
    await press(tester, find.text('日本旅行').first);
    server.edit('japan', {'usageCount': 25});
    await press(tester, find.byTooltip('刪除'));
    expect(find.text('會從 25 筆交易拿掉這個標籤，交易本身不會刪除。'), findsOneWidget);
    expect(has('改成停用就好'), findsOneWidget);
    expect(find.text('刪除後不能復原。'), findsOneWidget);
    expect(server.writes, isEmpty);
    server.lost.add('DELETE /api/tags/japan');
    await press(tester, '刪除');
    expect(find.text('已刪除「日本旅行」'), findsOneWidget);
    expect(server.to('DELETE /api/tags/japan'), hasLength(1));
    expect(find.text('24 筆'), findsNWidgets(2), reason: '清單沒有了，剩統計裡的');
  });

  testWidgets('刪除：讀不到筆數就先不刪；沒用過的直接說沒有影響', (tester) async {
    await open(tester);
    await press(tester, '舊家裝修');
    server.broken.add('/api/tags');
    await press(tester, find.byTooltip('刪除'));
    expect(find.text('讀不到這個標籤有幾筆交易，先不刪。'), findsOneWidget);
    expect(find.text('刪除'), findsNothing);
    server.broken.clear();
    await press(tester, find.text('再試一次').last);
    expect(find.text('沒有交易用到它。'), findsOneWidget);
    expect(has('改成停用就好'), findsNothing);
    await press(tester, '刪除');
    expect(find.text('舊家裝修'), findsNothing);
  });

  // ── 統計 ───────────────────────────────────────────────────

  testWidgets('統計：花得多的在前面，收入寫在下面，月份展開看分類', (tester) async {
    await open(tester);
    expect(server.lastStats, {
      'dateFrom': '2026-01-01',
      'dateTo': '2026-12-31',
    });
    expect(find.text('11,134'), findsOneWidget);
    expect(find.text('+137,000'), findsNWidgets(2));
    expect(find.text('71 筆'), findsOneWidget);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('5,880'), lessThan(top('2,898')));
    expect(top('2,898'), lessThan(top('2,356')));

    expect(find.text('1,500'), findsOneWidget, reason: '12 月的支出合計');
    expect(find.text('計程車'), findsNothing);
    await press(tester, '2026 年 12 月');
    expect(top('薪水'), lessThan(top('沒有分類')));
    expect(top('沒有分類'), lessThan(top('計程車')));

    await setAmountsHidden(true);
    addTearDown(() => setAmountsHidden(false));
    await tester.pump();
    expect(find.text('11,134'), findsNothing);
    expect(find.text('+137,000'), findsNothing);
    expect(find.text('1,500'), findsNothing);
  });

  testWidgets('統計的條件：期間、自己選日期、只看幾個、全部都有', (tester) async {
    await open(tester);
    await press(tester, '今年');
    await press(tester, '上個月');
    expect(server.lastStats, {
      'dateFrom': '2026-11-01',
      'dateTo': '2026-11-30',
    });

    await press(tester, find.widgetWithText(ApChip, '家人'));
    expect(server.lastStats['tagMode'], 'any');
    expect(find.text('全部都有'), findsNothing);
    await press(tester, find.widgetWithText(ApChip, '可報帳'));
    await press(tester, '全部都有');
    expect(server.lastStats['tagIds'], 'work,family');
    expect(server.lastStats['tagMode'], 'all');

    // 還在用的標籤刪掉了，不能留在條件裡。
    server.tags = [...server.tags.where((t) => t['id'] != 'work')];
    ledgerChanges.value++;
    await settle(tester);
    expect(server.lastStats['tagIds'], 'family');

    await press(tester, '上個月');
    await press(tester, '自己選日期');
    expect(server.lastStats.containsKey('dateFrom'), isFalse);
    await press(tester, '從');
    await press(tester, '今天');
    if (find.text('完成').evaluate().isNotEmpty) await press(tester, '完成');
    expect(server.lastStats['dateFrom'], '2026-12-24');
    expect(server.lastStats.containsKey('dateTo'), isFalse);
  });

  testWidgets('比較慢的舊條件不能蓋掉新的，讀不到時留著剛才的', (tester) async {
    await open(tester);
    server.broken.add('/api/tags/stats');
    await press(tester, '今年');
    await press(tester, find.text('全部').last);
    expect(find.text('這次沒有讀到，畫面是剛才的內容。'), findsOneWidget);
    expect(find.text('11,134'), findsOneWidget);
    server.broken.clear();
    server.stats = {
      ...server.stats,
      'combined': line(0, 0, 0),
      'perTag': <Json>[],
      'crossAnalysis': <Json>[],
    };
    await press(tester, '再試一次');
    expect(find.text('這段期間沒有貼標籤的交易'), findsOneWidget);
  });

  test('很快改了條件又改回來，數字是現在這個條件的', () async {
    final source = TagStatsSource();
    addTearDown(source.dispose);
    final slow = Completer<void>();
    final normal = server.tx.override!;
    Json only(int count) => {
      'perTag': <Json>[],
      'combined': line(count, 0, count),
      'crossAnalysis': <Json>[],
    };
    server.tx.override = (request) => request.url.path == '/api/tags/stats'
        ? reply(only(request.url.query.contains('tagIds') ? 1 : 9))
        : normal(request);
    source.follow([for (final row in server.tags) Tag.fromJson(row)]);
    await pumpEventQueue();
    expect(source.data!.combined.count, 9);

    final factory = ApiClient.testClientFactory!;
    ApiClient.testClientFactory = () => MockClient((request) async {
      if (request.url.query.contains('tagIds')) await slow.future;
      final sent = http.Request(request.method, request.url);
      return http.Response.fromStream(await factory().send(sent));
    });
    source.change(() => source.picked.add('work'));
    await pumpEventQueue();
    source.change(() => source.picked.remove('work'));
    slow.complete();
    await pumpEventQueue();
    expect(source.outdated, isFalse);
    expect(source.data!.combined.count, 9);
  });

  // ── 其他頁 ─────────────────────────────────────────────────

  testWidgets('選標籤的面板：沒有標籤時去新增，回來就能選', (tester) async {
    server.tags = [];
    ({List<String> add, List<String> remove})? picked;
    final item = Txn.fromJson(tx('a', '2026-12-24', 1, 'lunch', 'card', '店'));
    await openPage(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => picked = await txPickTags(context, [item]),
          child: const Text('開'),
        ),
      ),
      size: const Size(400, 900),
    );
    await press(tester, '開');
    expect(find.text('到標籤頁新增，回來就能在這裡選。'), findsOneWidget);
    await press(tester, find.widgetWithText(TextButton, '標籤').last);
    await press(tester, '新增標籤');
    await type(tester, '名稱', '旅行');
    await press(tester, '存好');
    await press(tester, find.byIcon(ApIcons.arrowLeft));
    await press(tester, '旅行');
    await press(tester, '完成');
    expect(picked?.add, ['n0']);

    server.tags = [tag('old', '舊的', active: false)];
    await press(tester, '開');
    expect(find.text('標籤都停用了'), findsOneWidget);
  });

  testWidgets('交易頁的篩選：標籤改名跟著變，刪掉就拿掉條件', (tester) async {
    await openPage(
      tester,
      const TransactionsScreen(
        initialFilter: TxFilter(tagIds: ['japan', 'family']),
      ),
      size: const Size(900, 1200),
    );
    expect(find.text('日本旅行'), findsWidgets);
    server.edit('japan', {'name': '東京'});
    ledgerChanges.value++;
    await settle(tester);
    expect(find.widgetWithText(ApChip, '東京'), findsOneWidget);
    server.tags = [...server.tags.where((t) => t['id'] != 'japan')];
    ledgerChanges.value++;
    await settle(tester);
    expect(find.widgetWithText(ApChip, '東京'), findsNothing);
    expect(find.widgetWithText(ApChip, '家人'), findsOneWidget);
    expect(server.tx.lastQuery['tagIds'], 'family');
    expect(ApiClient.instance.activeLedgerId, 'personal:fixture');
  });

  testWidgets('觸控大小與名稱', (tester) async {
    final handle = tester.ensureSemantics();
    for (final (name, page, steps) in <(String, Widget, List<Finder>)>[
      ('標籤', const TagsScreen(), [find.text('2026 年 12 月')]),
      ('表單', const TagsScreen(), [find.text('家人').first]),
      ('刪除', const TagsScreen(), [find.text('家人').first, find.byTooltip('刪除')]),
      ('授權', const CreditsScreen(), []),
      ('條款', const LegalScreen(LegalDocument.terms), [find.text('目錄')]),
    ]) {
      await openPage(tester, page, size: const Size(400, 7000));
      for (final step in steps) {
        await press(tester, step);
      }
      await expectLater(
        tester,
        meetsGuideline(androidTapTargetGuideline),
        reason: name,
      );
      await expectLater(
        tester,
        meetsGuideline(labeledTapTargetGuideline),
        reason: name,
      );
    }
    handle.dispose();
  });

  testWidgets('換到只能看的帳本時，表單不能存', (tester) async {
    await open(tester);
    await press(tester, find.text('家人').first);
    await ApiClient.instance.setActiveLedgerId('club', readOnly: true);
    await settle(tester);
    expect(enabled(tester, '存好修改'), isFalse);
  });
}
