// 交易明細的操作：就地改、照片、手續費、轉帳、來源。
import 'dart:convert';

import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/screens/transactions/tx_photos.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'tx_fixture.dart';

void main() {
  var changed = 0;

  Future<TxServer> show(
    WidgetTester tester,
    String id, {
    TxServer? server,
    bool readOnly = false,
  }) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    changed = 0;
    server ??= TxServer();
    await server.install(readOnly: readOnly);
    final json = server.rows.firstWhere((row) => row['id'] == id);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push<void>(
          MaterialPageRoute(
            builder: (_) => TransactionDetailScreen(
              transaction: Txn.fromJson(json),
              onChanged: () => changed += 1,
            ),
          ),
        );
    await tester.pumpAndSettle();
    return server;
  }

  testWidgets('分類就地改，只送出這一筆的分類', (tester) async {
    final server = await show(tester, 'market');
    await tester.tap(find.text('居家 › 日用品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('午餐'));
    await tester.pumpAndSettle();
    final body = jsonDecode(
      server.to('POST', '/api/transactions/batch-update').single.body,
    );
    expect(body['ids'], ['market']);
    expect(body['fields'], {'categoryId': 'lunch'});
    expect(find.text('餐飲 › 午餐'), findsOneWidget);
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    expect(changed, 1);
    // 重新讀取之後，發票與 AI 的標示還在。
    expect(find.textContaining('AB-12345678'), findsOneWidget);
    expect(find.text('刪除這筆'), findsOneWidget);
  });

  testWidgets('標籤可以加上與拿掉', (tester) async {
    final server = await show(tester, 'market');
    await tester.tap(find.text('家用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('家用').last);
    await tester.tap(find.text('可報帳'));
    await tester.pump();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    final bodies = [
      for (final request in server.to('POST', '/api/transactions/batch-tags'))
        jsonDecode(request.body),
    ];
    expect(bodies, [
      {
        'ids': ['market'],
        'tagIds': ['t-work'],
        'action': 'add',
      },
      {
        'ids': ['market'],
        'tagIds': ['t-home'],
        'action': 'remove',
      },
    ]);
    expect(find.text('可報帳'), findsOneWidget);
    expect(find.text('家用'), findsNothing);
  });

  testWidgets('外幣寫匯率、台幣與手續費，手續費可以點進去', (tester) async {
    await show(tester, 'hotel');
    expect(find.text('−¥28,000'), findsOneWidget);
    expect(find.text('1 JPY = 0.21 TWD'), findsOneWidget);
    expect(find.text('NT\$5,968'), findsOneWidget);
    await tester.tap(find.text('NT\$88'));
    await tester.pumpAndSettle();
    expect(find.text('國外刷卡手續費'), findsOneWidget);
    expect(find.text('看原本那筆'), findsOneWidget);
    expect(find.text('編輯這筆'), findsNothing);
    // 刪手續費會連原本那筆一起刪，要先講。
    await tester.tap(find.byTooltip('刪除'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('「日本旅行訂金」的手續費，原本那筆 −¥28,000 也會一起刪除'),
      findsOneWidget,
    );
  });

  testWidgets('轉帳顯示兩邊帳戶，只能改日期或刪除', (tester) async {
    await show(tester, 'out');
    expect(find.text('薪轉戶'), findsOneWidget);
    expect(find.text('現金回饋卡'), findsOneWidget);
    expect(find.text('編輯這筆'), findsNothing);
    expect(find.text('改日期'), findsOneWidget);
    expect(find.text('信用卡還款'), findsOneWidget);
    await tester.tap(find.byTooltip('刪除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('轉出和轉入兩邊會一起刪除'), findsOneWidget);
  });

  testWidgets('固定收支寫出是哪一條；AI 記的可以刪掉', (tester) async {
    await show(tester, 'rent');
    expect(find.textContaining('每月房租'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final server = await show(tester, 'market');
    const path = '/api/transactions/market/restore-ai-created';
    server.override = (request) =>
        request.url.path == path ? reply({'success': true}) : null;
    await tester.tap(find.text('刪除這筆'));
    await tester.pumpAndSettle();
    expect(server.to('POST', path), isEmpty, reason: '先確認');
    // 這個動作會刪掉交易，不能叫「還原」。
    expect(find.textContaining('還原'), findsNothing);
    expect(find.text('刪除 AI 記的「好鄰居超市」？'), findsOneWidget);
    expect(find.textContaining('刪除後無法復原'), findsOneWidget);
    await tester.tap(find.text('刪除這筆').last);
    await tester.pumpAndSettle();
    expect(server.to('POST', path), hasLength(1));
    expect(find.byType(TransactionDetailScreen), findsNothing);
    expect(changed, 1);
  });

  /// 打開的那一張現在畫在哪裡：畫面上最大的，其他縮圖都是 96。
  Rect photoAt(WidgetTester tester) => [
    for (final photo in find.byType(Image).evaluate())
      tester.getRect(find.byElementPredicate((one) => one == photo)),
  ].reduce((a, b) => b.width > a.width ? b : a);

  testWidgets('照片從縮圖放大，關掉時縮回去；底色只淡入，不從底下升起', (tester) async {
    fakePhotos();
    try {
      await show(tester, 'market');
      await loadPhotos(tester);
      final small = photoAt(tester);
      expect(small.size, const Size(96, 96));
      await tester.tapAt(small.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final early = photoAt(tester);
      expect(early.width, greaterThan(small.width));
      expect(early.width, lessThan(390));
      // 走直線：中心一直在縮圖和畫面中央的連線上，不會往旁邊晃。
      await tester.pumpAndSettle();
      final full = photoAt(tester);
      expect(full.width, 400);
      final line = full.center - small.center,
          step = early.center - small.center;
      expect(
        line.dx * step.dy - line.dy * step.dx,
        closeTo(0, line.distanceSquared * .02),
      );
      await tester.tap(find.byIcon(ApIcons.x));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(photoAt(tester).width, inExclusiveRange(96, 400));
      await tester.pumpAndSettle();
      expect(photoAt(tester), small);
    } finally {
      realPhotos();
    }
  });

  testWidgets('同一筆同時開在兩個分頁，照片照樣從按下去的那一張放大', (tester) async {
    fakePhotos();
    try {
      tester.view
        ..physicalSize = const Size(400, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = TxServer();
      await server.install();
      final market = server.rows.firstWhere((row) => row['id'] == 'market');
      Widget tab() => Navigator(
        onGenerateRoute: (_) => ApPageRoute<void>(
          builder: (_) => TransactionDetailScreen(
            transaction: Txn.fromJson(market),
            onChanged: () {},
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAssetPilotTheme(Brightness.light),
          home: IndexedStack(children: [tab(), tab()]),
        ),
      );
      await tester.pumpAndSettle();
      await loadPhotos(tester);
      await tester.tap(find.bySemanticsLabel('第 1 張照片').hitTestable());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('刪除這張照片'), findsOneWidget);
    } finally {
      realPhotos();
    }
  });

  testWidgets('縮圖還沒讀到、減少動態時，照片直接打開', (tester) async {
    fakePhotos();
    try {
      await show(tester, 'market'); // 沒有等照片讀好
      await tester.tap(find.bySemanticsLabel('第 1 張照片'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('刪除這張照片'), findsOneWidget);
      await tester.tap(find.byIcon(ApIcons.x));
      await tester.pumpAndSettle();
      await loadPhotos(tester);

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('第 1 張照片'));
      await tester.pump();
      await tester.pump();
      expect(photoAt(tester).width, 400);
      expect(tester.hasRunningAnimations, isFalse);
    } finally {
      realPhotos();
    }
  });

  testWidgets('照片可以看大圖與刪除，刪除前說明交易不受影響', (tester) async {
    fakePhotos();
    final server = await show(tester, 'market');
    const path = '/api/transactions/market/attachments/photo1';
    server.override = (request) {
      if (request.url.path != path) return null;
      server.rows = [
        for (final row in server.rows)
          row['id'] == 'market' ? {...row, 'attachmentCount': 1} : row,
      ];
      return reply({'success': true});
    };
    final photos = find.descendant(
      of: find.byType(TxPhotos),
      matching: find.byType(Image),
    );
    expect(photos, findsNWidgets(2));
    await tester.tap(photos.last);
    await tester.pumpAndSettle();
    expect(find.text('2／2'), findsOneWidget);
    await tester.tap(find.byTooltip('刪除這張照片'));
    await tester.pumpAndSettle();
    expect(find.textContaining('交易不受影響'), findsOneWidget);
    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    expect(server.to('DELETE', path), hasLength(1));
    expect(photos, findsOneWidget);
    realPhotos();
  });

  testWidgets('再記一筆帶入金額、帳戶與分類', (tester) async {
    await show(tester, 'egg');
    await tester.tap(find.text('再記一筆'));
    await tester.pumpAndSettle();
    final form = tester.widget<TransactionFormScreen>(
      find.byType(TransactionFormScreen),
    );
    expect(form.existing, isNull);
    expect(form.copyOf?.id, 'egg');
  });

  testWidgets('已經被刪掉的交易寫清楚，也不能再改', (tester) async {
    final server = TxServer();
    server.override = (request) => request.url.path == '/api/transactions/egg'
        ? reply({'error': 'x'}, 404)
        : null;
    await show(tester, 'egg', server: server);
    expect(find.textContaining('已經不在帳上'), findsOneWidget);
    expect(find.text('編輯這筆'), findsNothing);
    expect(find.byIcon(ApIcons.imagePlus), findsNothing);
  });

  testWidgets('讀不到最新內容時先顯示清單的資料，可以再試', (tester) async {
    final server = TxServer();
    var fail = true;
    server.override = (request) =>
        fail && request.url.path == '/api/transactions/egg'
        ? reply({'error': 'x'}, 500)
        : null;
    await show(tester, 'egg', server: server);
    expect(find.text('轉角早餐店'), findsOneWidget);
    expect(find.textContaining('沒有讀到最新的內容'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('再試一次'));
    await tester.pumpAndSettle();
    expect(find.textContaining('沒有讀到最新的內容'), findsNothing);
  });
}
