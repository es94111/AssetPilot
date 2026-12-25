// 記一筆測試共用的假伺服器與開啟方式。
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/form_draft_store.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/add/add_loader.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/ui/preferences.dart';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 測試裡的現在：帳本時區 2026-12-24 14:32（UTC+8）。
final fixtureUtcNow = DateTime.utc(2026, 12, 24, 6, 32);
const fixtureToday = '2026-12-24';

http.Response reply(Object? value, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

const _children = {
  'food': ['早餐', '午餐', '晚餐', '飲料', '咖啡', '點心', '食材'],
  'move': ['捷運', '停車', '加油'],
  'shop': ['日用品', '衣服'],
};
const _parents = {'food': '餐飲', 'move': '交通', 'shop': '購物'};

List<Map<String, dynamic>> fixtureCategories() => [
  for (final MapEntry(key: id, value: name) in _parents.entries) ...[
    {'id': id, 'name': name, 'type': 'expense', 'parentId': ''},
    for (final child in _children[id]!)
      {'id': child, 'name': child, 'type': 'expense', 'parentId': id},
  ],
  {'id': 'in', 'name': '收入', 'type': 'income', 'parentId': ''},
  {'id': '薪資', 'name': '薪資', 'type': 'income', 'parentId': 'in'},
  {'id': '獎金', 'name': '獎金', 'type': 'income', 'parentId': 'in'},
];

Map<String, dynamic> _account(
  String id,
  String category,
  num balance, {
  String currency = 'TWD',
  num fee = 0,
  bool active = true,
}) => {
  'id': id,
  'name': id,
  'category': category,
  'balance': balance,
  'currency': currency,
  'overseasFeeRate': fee,
  'isActive': active,
};

List<Map<String, dynamic>> fixtureAccounts() => [
  _account('行動支付', 'cash', 1240),
  _account('現金回饋卡', 'credit_card', -12450, fee: 1.5),
  _account('薪轉戶', 'bank', 186400),
  _account('日幣帳戶', 'bank', 52000, currency: 'JPY'),
  _account('舊卡', 'credit_card', 0, active: false),
];

/// 一筆過去的交易。[time] 是帳本時區的建立時間。
Map<String, dynamic> past(
  String category,
  String date, {
  String time = '14:30',
  String account = '行動支付',
  num amount = 100,
  String note = '',
}) => {
  'id': 'past-$date-$time-$category',
  'type': 'expense',
  'categoryId': category,
  'accountId': account,
  'date': date,
  'amount': amount,
  'note': note,
  'createdAt': DateTime.parse('${date}T$time:00+08:00').millisecondsSinceEpoch,
};

/// 平常的習慣：下午喝咖啡用行動支付，搭捷運用薪轉戶，早上吃早餐。
List<Map<String, dynamic>> fixtureHistory() => [
  past('咖啡', '2026-12-24', time: '09:10', amount: 266),
  for (var d = 10; d < 24; d++) ...[
    past('午餐', '2026-12-$d', time: '12:10', account: '現金回饋卡', note: '水餃'),
    past('晚餐', '2026-12-$d', time: '18:40', account: '現金回饋卡'),
    past('早餐', '2026-12-$d', time: '08:10'),
    if (d.isEven) past('咖啡', '2026-12-$d', time: '14:40', note: '路易莎'),
    if (d % 3 == 0) past('捷運', '2026-12-$d', time: '15:20', account: '薪轉戶'),
    if (d % 4 == 0) past('點心', '2026-12-$d', time: '15:00'),
    if (d % 5 == 0) past('日用品', '2026-12-$d', time: '20:00'),
  ],
];

/// 假伺服器。[on] 可以攔下任何請求，回傳 null 就照預設回應。
class FakeServer {
  FakeServer({this.on, List<Map<String, dynamic>>? history})
    : history = history ?? fixtureHistory();

  http.Response? Function(
    String method,
    String path,
    Map<String, dynamic> body,
  )?
  on;
  final List<Map<String, dynamic>> history;
  final List<Map<String, dynamic>> accounts = fixtureAccounts();
  final List<Map<String, dynamic>> categories = fixtureCategories();

  /// 依序收到的寫入：`POST /api/transactions`、`DELETE …`。
  final List<String> calls = [];
  final List<Map<String, dynamic>> bodies = [];
  final List<String> reads = [];
  int _ids = 0;

  List<Map<String, dynamic>> sent(String call) => [
    for (final (index, name) in calls.indexed)
      if (name == call) bodies[index],
  ];

  http.Client client() => MockClient((request) async {
    final (method, path) = (request.method, request.url.path);
    final decoded = request.body.startsWith('{')
        ? jsonDecode(request.body) as Map<String, dynamic>
        : <String, dynamic>{};
    if (method == 'GET') {
      reads.add('${request.url}');
    } else {
      calls.add('$method $path');
      bodies.add(decoded);
    }
    final custom = on?.call(method, path, decoded);
    if (custom != null) return custom;
    return switch ((method, path)) {
      ('GET', '/api/accounts') => reply(accounts),
      ('GET', '/api/categories') => reply(categories),
      ('GET', '/api/transactions') => reply({'data': history, 'totalPages': 1}),
      ('GET', '/api/home') => reply({'today': fixtureToday, 'hour': 14.53}),
      ('GET', '/api/tags') => reply([
        {'id': 't1', 'name': '出差', 'isActive': true},
        {'id': 't2', 'name': '聚餐', 'isActive': true},
        {'id': 't3', 'name': '舊標籤', 'isActive': false},
      ]),
      ('GET', '/api/exchange-rates') => reply({
        'rates': [
          {'currency': 'USD', 'rateToTwd': 32.5},
          {'currency': 'JPY', 'rateToTwd': .21},
        ],
        'settings': {
          'autoUpdate': false,
          'lastSyncedAt': 0,
          'sharedLedger': false,
        },
      }),
      ('POST', '/api/transactions') => reply({
        'id': 'new-${++_ids}',
        'twdAmount': decoded['amount'],
        'fxFee': 0,
        'inserted': true,
      }, 201),
      ('POST', '/api/transactions/transfer') => reply({
        'ok': true,
        'transferOut': {'id': 'out-${++_ids}'},
        'transferIn': {'id': 'in-$_ids'},
      }, 201),
      ('PUT' || 'DELETE', _) => reply({'ok': true}),
      _ => reply({'error': 'not found'}, 404),
    };
  });
}

/// 讓帳本時區變成台北，不受執行測試的電腦影響。
Future<void> fixtureZone() async {
  ApiClient.testClientFactory = FakeServer().client;
  await LedgerClock.refresh();
}

/// 每個測試前後的重設。
void setUpAdd() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    FormDraftStore.overrideBackend = {};
    OfflineDraftStore.overrideBackend = {};
    LedgerClock.overrideUtcNow = () => fixtureUtcNow;
    LedgerClock.reset();
    AddLoader.forget();
    await ApiClient.instance.setActiveLedgerId('');
    await OfflineDraftService.instance.bind(userId: 'u', ledgerId: '');
  });
  tearDown(() async {
    ConnectivityService.instance.isOnline.value = true;
    OfflineDraftService.instance.pause();
    ApiClient.testClientFactory = null;
    FormDraftStore.overrideBackend = null;
    OfflineDraftStore.overrideBackend = null;
    LedgerClock.overrideUtcNow = null;
    await setAmountsHidden(false);
  });
}

/// 記錄震動，回傳的清單會持續增加。
List<String> recordHaptics(WidgetTester tester) {
  final log = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method.startsWith('HapticFeedback')) {
        log.add('${call.arguments}');
      }
      return null;
    },
  );
  return log;
}

/// 從一個有「首頁」兩字的頁面打開記一筆，回傳關閉時的結果。
Future<ValueNotifier<Object?>> openAdd(
  WidgetTester tester,
  FakeServer server, [
  TransactionFormScreen screen = const TransactionFormScreen(),
]) async {
  ApiClient.testClientFactory = server.client;
  final result = ValueNotifier<Object?>('open');
  await tester.pumpWidget(
    const MaterialApp(
      home: Scaffold(body: Center(child: Text('首頁'))),
    ),
  );
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .push<bool>(MaterialPageRoute(builder: (_) => screen))
      .then((value) => result.value = value);
  await tester.pumpAndSettle();
  return result;
}

/// 按鍵盤，例如 `120+35`。
Future<void> press(WidgetTester tester, String keys) async {
  const labels = {'+': '加', '-': '減', '*': '乘以', '/': '除以', '.': '小數點'};
  for (final key in keys.split('')) {
    await tester.tap(find.bySemanticsLabel(labels[key] ?? key).last);
    await tester.pump();
  }
}

Finder get saveButton => find.byKey(const ValueKey('add-save'));
Finder category(String id) => find.byKey(ValueKey('add-category-$id'));

/// 捲到看得到再點，矮螢幕的分類只有一排。
Future<void> choose(WidgetTester tester, String id) async {
  await tester.ensureVisible(category(id));
  await tester.pump();
  await tester.tap(category(id));
  await tester.pump();
}

String shownAmount(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('add-amount'))).data!;

Txn fixtureTxn([Map<String, dynamic> more = const {}]) => Txn.fromJson({
  'id': 'old',
  'type': 'expense',
  'amount': 390,
  'date': '2026-12-20',
  'categoryId': '晚餐',
  'accountId': '現金回饋卡',
  'note': '和風拉麵',
  'currency': 'TWD',
  ...more,
});

/// 手機裡留著一份沒存的內容。
Future<void> keepUnfinished(Map<String, dynamic> draft) =>
    FormDraftStore.save('u', '', draft);
