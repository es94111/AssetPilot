// 打店名或備註時建議分類。規則和網頁的 useSuggestions.ts 相同：兩個字以上、停 250 毫秒
// 才問、最多三個、只是提示，讀不到就安靜不顯示。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/notification_capture.dart';
import 'package:assetpilot/screens/add/category_grid.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'add_harness.dart';

const _path = '/api/transactions/suggestions';

/// 建議的請求另外記下來，要等多久由 [answer] 決定。
class _Server extends FakeServer {
  _Server([this.answer]);

  FutureOr<http.Response> Function(Uri url)? answer;
  final asked = <http.BaseRequest>[];

  /// 分類要等到這時才回答。
  Future<void>? wait;

  List<String> get notes => [
    for (final request in asked) request.url.queryParameters['note']!,
  ];

  @override
  http.Client client() {
    final rest = super.client();
    return MockClient((request) async {
      if (request.url.path != _path) {
        if (request.url.path == '/api/categories') await wait;
        return http.Response.fromStream(
          await rest.send(
            http.Request(request.method, request.url)
              ..headers.addAll(request.headers)
              ..bodyBytes = request.bodyBytes,
          ),
        );
      }
      asked.add(request);
      return await answer?.call(request.url) ?? suggest(['點心']);
    });
  }
}

http.Response suggest(List<String> ids, {bool enabled = true}) => reply({
  'enabled': enabled,
  'suggestions': enabled
      ? [
          for (final id in ids)
            {
              'categoryId': id,
              'categoryName': id,
              'parentName': '餐飲',
              'confidence': .8,
              'matchedCount': 3,
            },
        ]
      : null,
});

void main() {
  setUpAdd();

  Future<_Server> open(
    WidgetTester tester, {
    FutureOr<http.Response> Function(Uri url)? answer,
    TransactionFormScreen screen = const TransactionFormScreen(),
    Size size = const Size(393, 852),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _Server(answer);
    await openAdd(tester, server, screen);
    return server;
  }

  Future<void> openNote(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('add-note')));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).last, text);
    await tester.pump();
  }

  Future<void> done(WidgetTester tester) async {
    await tester.tap(find.text('完成').last);
    await tester.pumpAndSettle();
  }

  Future<void> note(WidgetTester tester, String text) async {
    await openNote(tester);
    await type(tester, text);
    await done(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  /// 畫面上由左到右、由上到下的分類。
  List<String> tiles(WidgetTester tester) => [
    for (final widget in tester.widgetList(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('add-category-'),
      ),
    ))
      (widget.key! as ValueKey<String>).value.substring(13),
  ];

  bool chosen(WidgetTester tester) => tester
      .widgetList<CategoryTile>(find.byType(CategoryTile))
      .any((tile) => tile.selected);

  testWidgets('建議排在最前面，要自己按才算', (tester) async {
    final server = await open(
      tester,
      answer: (_) => suggest(['衣服', '點心', '加油', '停車']),
    );
    final before = tiles(tester);
    expect(find.text('這時候常用'), findsNothing);
    expect(find.text('建議'), findsNothing);
    await press(tester, '120');
    await note(tester, '路易莎');

    final url = server.asked.single.url;
    expect(url.queryParameters, {'type': 'expense', 'note': '路易莎'});
    expect(find.text('建議'), findsOneWidget);
    expect(tiles(tester).take(3), ['衣服', '點心', '加油'], reason: '最多三個');
    expect(tiles(tester), hasLength(before.length), reason: '不能多一排，會擠到下面');
    expect(tiles(tester).toSet(), hasLength(before.length), reason: '不重複');
    expect(chosen(tester), isFalse);

    await choose(tester, '衣服');
    expect(chosen(tester), isTrue);
    expect(shownAmount(tester), '120');
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    final body = server.sent('POST /api/transactions').single;
    expect(body, containsPair('categoryId', '衣服'));
    expect(body, containsPair('note', '路易莎'));
  });

  testWidgets('一個字不問；停 250 毫秒才問一次；清空就換回平常的', (tester) async {
    final server = await open(tester);
    final before = tiles(tester);
    await openNote(tester);
    await type(tester, '路');
    await tester.pump(const Duration(seconds: 1));
    await type(tester, '路易');
    await tester.pump(const Duration(milliseconds: 200));
    await type(tester, '路易莎');
    await tester.pump(const Duration(milliseconds: 249));
    expect(server.asked, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(server.notes, ['路易莎']);
    await done(tester);
    expect(server.notes, ['路易莎'], reason: '關掉面板後同樣的字不用再問');
    expect(find.text('建議'), findsOneWidget);

    await note(tester, '');
    expect(server.asked, hasLength(1));
    expect(find.text('建議'), findsNothing);
    expect(tiles(tester), before);
  });

  testWidgets('沒按完成就關掉，建議照原本的備註', (tester) async {
    final server = await open(tester);
    await openNote(tester);
    await type(tester, '加油站');
    await tester.pump(const Duration(milliseconds: 300));
    expect(server.notes, ['加油站']);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('建議'), findsNothing);
  });

  testWidgets('比較慢的舊回應不會蓋掉新的', (tester) async {
    final slow = Completer<http.Response>();
    final server = await open(
      tester,
      answer: (url) =>
          url.queryParameters['note'] == '加油' ? slow.future : suggest(['日用品']),
    );
    await openNote(tester);
    await type(tester, '加油');
    await tester.pump(const Duration(milliseconds: 300));
    await type(tester, '全聯');
    await tester.pump(const Duration(milliseconds: 300));
    await done(tester);
    expect(server.notes, ['加油', '全聯']);
    slow.complete(suggest(['加油']));
    await tester.pumpAndSettle();
    expect(tiles(tester).first, '日用品');
  });

  testWidgets('換成收入重新問，舊的先收起來；轉帳不問', (tester) async {
    final server = await open(
      tester,
      answer: (url) =>
          suggest([url.queryParameters['type'] == 'income' ? '獎金' : '點心']),
    );
    await note(tester, '公司');
    await tester.tap(find.text('收入'));
    await tester.pump();
    expect(find.text('建議'), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(server.asked.last.url.queryParameters['type'], 'income');
    expect(tiles(tester).first, '獎金');

    await tester.tap(find.text('轉帳'));
    await tester.pump(const Duration(seconds: 1));
    expect(server.asked, hasLength(2));
  });

  testWidgets('修改以前的帳不問，再記一筆會問', (tester) async {
    final server = await open(
      tester,
      screen: TransactionFormScreen(existing: fixtureTxn()),
    );
    await tester.pump(const Duration(seconds: 1));
    await note(tester, '路易莎');
    expect(server.asked, isEmpty);
    expect(find.text('建議'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await openAdd(tester, server, TransactionFormScreen(copyOf: fixtureTxn()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(server.notes, ['和風拉麵']);
  });

  testWidgets('通知帶來的店名也問；分類比較慢才讀到，建議一樣看得到', (tester) async {
    final categories = Completer<void>();
    final server = _Server();
    final screen = TransactionFormScreen(
      notificationDraft: NotificationDraft.fromMap('u', {
        'id': 'a' * 32,
        'sourceName': 'LINE Pay',
        'merchant': '路易莎咖啡',
        'status': 'ready',
        'amount': '120',
        'currency': 'TWD',
      }),
    );
    await openAdd(tester, server..wait = categories.future, screen);
    await tester.pump(const Duration(seconds: 1));
    expect(server.notes, ['路易莎咖啡']);
    categories.complete();
    await tester.pumpAndSettle();
    expect(find.text('建議'), findsOneWidget);
    expect(tiles(tester).first, '點心');
  });

  for (final (name, answer) in <(String, http.Response Function())>[
    ('智慧輔助關掉', () => suggest(const [], enabled: false)),
    ('伺服器出錯', () => reply({'error': '忙碌'}, 500)),
    ('回應是網頁', () => http.Response('<html></html>', 200)),
    ('沒有網路', () => throw http.ClientException('x')),
    ('分類已經刪掉', () => suggest(['不在了'])),
  ]) {
    testWidgets('$name：照平常的樣子，不說讀不到', (tester) async {
      await open(tester, answer: (_) => answer());
      final before = tiles(tester);
      await note(tester, '路易莎');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('建議'), findsNothing);
      expect(tiles(tester), before);
      expect(find.byIcon(ApIcons.circleAlert), findsNothing);
    });
  }

  testWidgets('連續記帳：下一筆不留著上一筆的建議', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('add-continuous')));
    await press(tester, '120');
    await note(tester, '路易莎');
    await choose(tester, '點心');
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    expect(find.text('建議'), findsNothing);
  });

  testWidgets('問的是打開時的那本帳，途中換了帳本也一樣', (tester) async {
    await ApiClient.instance.setActiveLedgerId('shared');
    final server = await open(tester);
    await ApiClient.instance.setActiveLedgerId('other');
    await note(tester, '路易莎');
    expect(server.asked.single.headers[ApiClient.ledgerHeader], 'shared');
  });

  testWidgets('關掉記一筆之後不再問', (tester) async {
    final server = await open(tester);
    await openNote(tester);
    await type(tester, '路易莎');
    await done(tester);
    final asked = server.asked.length;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(server.asked.length, asked);
  });

  testWidgets('矮的手機、橫放、平板、大字：建議看得到，金額與存好還在', (tester) async {
    for (final (size, scale) in const [
      (Size(360, 640), 1.0),
      (Size(360, 640), 2.0),
      (Size(852, 393), 1.0),
      (Size(834, 1112), 1.0),
    ]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(
        tester,
        size: size,
        answer: (_) => suggest(['衣服', '加油', '停車']),
      );
      await press(tester, '120');
      final save = tester.getRect(saveButton);
      final amount = tester.getRect(find.byKey(const ValueKey('add-amount')));
      await note(tester, '路易莎');
      expect(tiles(tester).first, '衣服', reason: '$size $scale');
      expect(tester.getRect(saveButton), save, reason: '$size $scale');
      expect(
        tester.getRect(find.byKey(const ValueKey('add-amount'))),
        amount,
        reason: '$size $scale',
      );
      expect(tester.takeException(), isNull);
      await choose(tester, '衣服');
      expect(chosen(tester), isTrue);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
