// 對帳測試共用的假伺服器：比對結果、格式、交易都存在記憶體裡，會認識別碼，
// 還能模擬「有做完但沒收到回應」。日期固定在 2026/12/24。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../home/fixture.dart';
import '../plan/plan_data.dart' show account, planCategories;

export '../home/fixture.dart' show Json, reply;

/// 32 位的識別碼，和伺服器的格式相同。
String idOf(int number) => '$number'.padLeft(32, 'a');

const statementCsv =
    '戶名：王小明\n帳號,123-456\n交易日期,摘要,支出金額,存入金額,帳戶餘額\n'
    '2026/12/01,薪資,,"52,000","60,000"\n'
    '2026/12/03,ATM 提款,"3,000",,"57,000"\n'
    '2026/12/10,全聯福利中心 內湖店,320,,"56,680"\n';

Json diff(
  int id,
  String kind,
  String date, {
  bool income = false,
  num bank = 0,
  num ledger = 0,
  String bankText = '',
  String ledgerText = '',
  String ledgerId = '',
  int line = 0,
}) => {
  'id': idOf(id),
  'kind': kind,
  'confidence': 'none',
  'date': date,
  'direction': income ? 'credit' : 'debit',
  'statementAmount': bank,
  'ledgerAmount': ledger,
  'difference': ledger - bank,
  'statementDescription': bankText,
  'ledgerDescription': ledgerText,
  'ledgerId': ledgerId,
  'statementLine': line,
};

/// 一般的一次：金額不同一筆、銀行有兩筆、帳上有一筆、期間以外一筆。
List<Json> someDiffs() => [
  diff(
    1,
    'amount_mismatch',
    '2026-12-05',
    bank: 320,
    ledger: 240,
    bankText: '全聯福利中心 內湖店',
    ledgerText: '全聯買菜',
    ledgerId: 't1',
    line: 6,
  ),
  diff(
    2,
    'statement_only',
    '2026-12-12',
    bank: 1280,
    bankText: '中華電信費',
    line: 9,
  ),
  diff(
    3,
    'statement_only',
    '2026-12-20',
    income: true,
    bank: 35,
    bankText: '利息',
    line: 14,
  ),
  diff(
    4,
    'ledger_only',
    '2026-12-18',
    ledger: 450,
    ledgerText: '朋友聚餐',
    ledgerId: 't2',
  ),
  diff(
    5,
    'ledger_only',
    '2027-01-01',
    ledger: 99,
    ledgerText: '跨年飲料',
    ledgerId: 't3',
  ),
];

class ReconcileServer extends FakeHomeServer {
  List<Json> accounts = [
    account('bank', '玉山銀行', balance: 182400),
    account('card', '現金回饋卡', kind: 'credit_card'),
    account('usd', '美元帳戶', currency: 'USD'),
    account('old', '舊信用卡', kind: 'credit_card', active: false),
  ];

  /// 每一次對帳，新的在前面。
  final sessions = <Json>[];
  final items = <String, List<Json>>{};

  /// 下一次匯入會比對出什麼。
  List<Json> nextItems = someDiffs();
  final formats = <Json>[];
  final transactions = <Json>[
    _tx('t1', '2026-12-05', 240, '全聯買菜', 'out'),
    _tx('t2', '2026-12-18', 450, '朋友聚餐', 'out'),
    _tx('t3', '2027-01-01', 99, '跨年飲料', 'out'),
    _tx('t9', '2026-11-12', 1280, '中華電信費', 'phone'),
  ];

  /// 帳本存好的匯率。
  Map<String, num> rates = {'USD': 31.5};

  /// 登入的人有哪些帳本。
  List<Json> ledgers = [];
  final _refs = <String, String>{};

  /// 做完了但回應不見，例如 `POST /api/transactions`。只發生一次。
  final lost = <String>{};

  /// 直接回這個狀態。只發生一次。
  final refused = <String, (int, Object)>{};

  /// 這個請求要等很久。
  final slow = <String, Duration>{};
  int _ids = 100, _clock = 2000;

  static Json _tx(
    String id,
    String date,
    num amount,
    String note,
    String category, {
    String account = 'bank',
    String type = 'expense',
  }) => {
    'id': id,
    'type': type,
    'amount': amount,
    'originalAmount': amount,
    'currency': 'TWD',
    'fxRate': '1',
    'date': date,
    'categoryId': category,
    'accountId': account,
    'note': note,
    'excludeFromStats': false,
    'tags': <Object>[],
    'updatedAt': 1000,
  };

  Json tx(String id) => transactions.firstWhere((t) => t['id'] == id);

  void start() {
    install();
    LedgerClock.reset();
    LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 12);
    LedgerClock.tick();
    addTearDown(() {
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
    });
  }

  String addSession({
    String filename = '玉山銀行_202612.csv',
    String? accountId = 'bank',
    List<Json>? diffs,
    Map<String, int> skipped = const {},
    String currency = 'TWD',
  }) {
    final id = idOf(++_ids);
    final found = diffs ?? nextItems;
    int count(String kind) => found.where((i) => i['kind'] == kind).length;
    sessions.insert(0, {
      'id': id,
      'accountId': accountId,
      'sourceKind': 'bank',
      'sourceFormat': 'csv',
      'filename': filename,
      'currency': currency,
      'periodStart': '2026-12-01',
      'periodEnd': '2026-12-31',
      'statementTotal': 24,
      'ledgerTotal': 23,
      'matchedCount': 21,
      'counts': {
        for (final kind in ['ledger_only', 'statement_only', 'amount_mismatch'])
          kind: count(kind),
      },
      'createdAt': DateTime.utc(2026, 12, 24, 1, 30).millisecondsSinceEpoch,
      'skippedTypes': skipped,
    });
    items[id] = found;
    return id;
  }

  @override
  Future<http.Response> handle(http.Request request) async {
    final name = '${request.method} ${request.url.path}';
    if (slow.remove(name) case final wait?) await Future<void>.delayed(wait);
    if (refused.remove(name) case (final status, final body)?) {
      requests.add(request);
      return reply(body, status);
    }
    if (down || broken.contains(request.url.path)) return super.handle(request);
    final answer = _answer(request);
    if (answer == null) return super.handle(request);
    requests.add(request);
    if (lost.remove(name)) throw const SocketException('lost');
    return answer;
  }

  http.Response? _answer(http.Request request) {
    final parts = request.url.pathSegments.skip(1).toList();
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    return switch (parts) {
      ['accounts'] => reply(accounts),
      ['categories'] => reply(planCategories),
      ['ledgers'] => reply(ledgers),
      ['reconciliation', 'sessions'] => reply({'sessions': sessions}),
      ['reconciliation', 'sessions', final id] =>
        items[id] == null
            ? reply({'error': '找不到對帳紀錄'}, 404)
            : reply({
                'session': sessions.firstWhere((s) => s['id'] == id),
                'items': items[id],
              }),
      ['reconciliation', 'import'] => reply({
        'sessionId': addSession(
          filename: '${body['filename']}',
          accountId: body['accountId'] as String?,
        ),
      }, 201),
      ['reconciliation', 'profiles'] => _formats(request, body),
      ['exchange-rates', ...] => reply({
        'rates': [
          for (final MapEntry(:key, :value) in rates.entries)
            {'currency': key, 'rateToTwd': value},
        ],
      }),
      ['transactions'] when request.method == 'POST' => _create(body),
      ['transactions'] => reply({
        'data': [
          for (final tx in transactions)
            if ('${tx['note']}'.contains(
                  request.url.queryParameters['keyword'] ?? '',
                ) &&
                tx['type'] == request.url.queryParameters['type'])
              tx,
        ],
        'totalPages': 1,
      }),
      ['transactions', final id] => _one(request, id, body),
      _ => null,
    };
  }

  http.Response _formats(http.Request request, Json body) {
    switch (request.method) {
      case 'POST':
        formats.removeWhere((f) => f['name'] == body['name']);
        final row = {
          'id': idOf(++_ids),
          'name': body['name'],
          'profile': body['profile'],
          'updatedAt': ++_clock,
        };
        formats.insert(0, row);
        return reply({'profile': row}, 201);
      case 'DELETE':
        formats.removeWhere(
          (f) => f['id'] == request.url.queryParameters['id'],
        );
        return reply({'success': true});
    }
    return reply({'profiles': formats});
  }

  http.Response _create(Json body) {
    final ref = body['clientRef'] as String;
    if (_refs[ref] case final id? when transactions.any((t) => t['id'] == id)) {
      return reply({'id': id, 'inserted': false});
    }
    final id = 'n${++_ids}';
    _refs[ref] = id;
    transactions.add(_stored(id, body));
    return reply({'id': id, 'inserted': true}, 201);
  }

  Json _stored(String id, Json body) => {
    ..._tx(
      id,
      '${body['date']}',
      body['amount'] as num,
      '${body['note']}',
      '${body['categoryId'] ?? ''}',
      account: '${body['accountId'] ?? ''}',
      type: '${body['type']}',
    ),
    // 和真的伺服器一樣，台幣只記整數，原本的金額另外留著。
    'amount': ((body['amount'] as num) * (body['fxRate'] as num? ?? 1)).round(),
    'originalAmount': body['amount'],
    'currency': body['currency'],
    'fxRate': '${body['fxRate'] ?? 1}',
    'updatedAt': ++_clock,
  };

  http.Response _one(http.Request request, String id, Json body) {
    final at = transactions.indexWhere((t) => t['id'] == id);
    if (at < 0) return reply({'error': '找不到交易'}, 404);
    switch (request.method) {
      case 'DELETE':
        transactions.removeAt(at);
        return reply({'success': true});
      case 'PUT':
        if (body['expectedUpdatedAt'] != transactions[at]['updatedAt']) {
          return reply({'error': '此筆已被其他裝置修改'}, 409);
        }
        transactions[at] = _stored(id, body);
        return reply({'success': true});
    }
    return reply(transactions[at]);
  }
}

/// 下一次挑檔案會拿到這一個。
FakeFileExchange pickNext(String name, String text, {List<int>? bytes}) {
  final folder = Directory.systemTemp.createTempSync('reconcile');
  addTearDown(() {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });
  final file = File('${folder.path}/$name')
    ..writeAsBytesSync(bytes ?? utf8.encode(text));
  final exchange = FakeFileExchange()
    ..next = PickedFile(file: file, name: name, size: file.lengthSync());
  final before = FileExchange.instance;
  FileExchange.instance = exchange;
  addTearDown(() => FileExchange.instance = before);
  return exchange;
}
