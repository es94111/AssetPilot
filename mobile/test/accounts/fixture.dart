// 帳戶頁測試共用的假伺服器。規則照後端：版本不同回 409、有交易的帳戶不能刪、
// 還款照欠款比例分到每張卡。
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/credit_card_repayment_allocation.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart' show addTearDown;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/tx_fixture.dart' show Json, TxServer, reply, tx;

export '../ui/tx_fixture.dart' show Json, reply, tx;
export 'steps.dart';

const _rates = {'TWD': 1.0, 'USD': 32.0, 'JPY': .21};

Json account(
  String id,
  String name,
  String category,
  num balance, [
  Json more = const {},
]) {
  final currency = more['currency'] ?? 'TWD';
  return {
    'id': id,
    'name': name,
    'category': category,
    'currency': currency,
    'balance': balance,
    'twdAccumulated': (balance * (_rates[currency] ?? 1)).round(),
    'initialBalance': 0,
    'linkedBankId': null,
    'overseasFeeRate': 0,
    'statementClosingDay': null,
    'excludeFromTotal': false,
    'isActive': true,
    'updatedAt': 1000,
    ...more,
  };
}

/// 結帳日是 5 號的卡，今天是 12/24。
const closing5 = {
  'statementClosingDay': 5,
  'cycleStart': '2026-12-06',
  'cycleEnd': '2027-01-05',
  'cycleSpending': 3280,
  'lastCycleStart': '2026-11-06',
  'lastCycleEnd': '2026-12-05',
  'lastCycleSpending': 14200,
  'lastCyclePayment': 14200,
};

List<Json> sampleAccounts() => [
  account('bank', '薪轉戶', 'bank', 186400),
  account('cash', '現金', 'cash', 3150),
  account('pay', '行動支付', 'virtual_wallet', 1240),
  account('yen', '日幣帳戶', 'bank', 52000, {'currency': 'JPY'}),
  account('card', '現金回饋卡', 'credit_card', -12450, {
    ...closing5,
    'linkedBankId': 'bank',
    'overseasFeeRate': 1.5,
  }),
  account('trip', '旅行卡', 'credit_card', -86.5, {
    'currency': 'USD',
    'linkedBankId': 'bank',
    'statementClosingDay': 24,
    'cycleStart': '2026-11-25',
    'cycleEnd': '2026-12-24',
    'cycleSpending': 86.5,
  }),
  account('broker', '證券戶', 'securities', 25000),
  account('old', '舊卡', 'credit_card', 0, {'isActive': false}),
];

class AccountServer {
  AccountServer({List<Json>? accounts})
    : accounts = accounts ?? sampleAccounts();

  List<Json> accounts;
  num stocks = 1173000;
  List<String> missingRates = const [];
  List<Json> rows = [
    for (final row in TxServer.sample())
      {...row, 'repaymentSummaryId': row['repaymentSummaryId'] ?? ''},
  ];
  final Map<String, num> rates = {'USD': 32.0, 'JPY': .21};
  Json settings = {'autoUpdate': true, 'lastSyncedAt': 1798092000000};
  final Map<String, Json> summaries = {};

  /// 記過的轉帳識別碼。
  final transfers = <Object?>{};

  /// S2 完成之前的伺服器沒有走勢。
  bool hasHistory = true;
  bool down = false;

  /// 先問它，回傳 null 才照平常的方式回答；丟出例外就是連不上。
  http.Response? Function(http.Request request)? override;

  /// 回傳的工作做完之前，先不回答這個請求，用來模擬比較慢的回應。
  Future<void>? Function(http.Request request)? hold;

  /// 做完之後回應卻沒送到：這些寫入會真的生效，但 App 收到 504。
  final loseReply = <String>{};
  final requests = <http.Request>[];

  Iterable<http.Request> to(String method, String path) =>
      requests.where((r) => r.method == method && r.url.path == path);

  Iterable<http.Request> get writes => requests.where((r) => r.method != 'GET');

  Json byId(String id) => accounts.firstWhere((a) => a['id'] == id);

  Json get netWorth {
    num sum(bool Function(Json a) test) => accounts
        .where((a) => a['excludeFromTotal'] != true && test(a))
        .where((a) => !missingRates.contains(a['currency']))
        .fold<num>(0, (total, a) => total + (a['twdAccumulated'] as num));
    bool debt(Json a) => a['category'] == 'credit_card' && a['balance'] < 0;
    final (cash, owed) = (sum((a) => !debt(a)), sum(debt));
    return {
      'total': cash + owed + stocks,
      'cash': cash,
      'stocks': stocks,
      'debt': owed,
      'unpricedStocks': 0,
      'missingRates': missingRates,
    };
  }

  /// 伺服器這時才做完先前沒有回應的請求。
  http.Response apply(http.Request request) => _answer(request);

  http.Response _answer(http.Request request) {
    final (method, path) = (request.method, request.url.path);
    final query = request.url.queryParameters;
    final body = request.body.startsWith('{')
        ? jsonDecode(request.body) as Json
        : <String, dynamic>{};
    switch ((method, path)) {
      case ('GET', '/api/home'):
        // 帳本時區是 UTC+8。
        final now = LedgerClock.overrideUtcNow!().add(const Duration(hours: 8));
        return reply({
          'today': _day(now),
          'hour': now.hour + now.minute / 60,
          'netWorth': netWorth,
        });
      case ('GET', '/api/accounts'):
        return reply(accounts);
      case ('GET', '/api/categories'):
        return reply(TxServer.categories);
      case ('GET', '/api/transactions'):
        return _transactions(query);
      case ('GET', '/api/user/settings/default-currency'):
        return reply({'defaultCurrency': 'TWD'});
      case ('POST', '/api/accounts'):
        accounts = [
          ...accounts,
          account(
            'new-${accounts.length}',
            body['name'],
            body['category'],
            body['initialBalance'],
            {
              'currency': body['currency'],
              'initialBalance': body['initialBalance'],
            },
          ),
        ];
        return reply({'id': accounts.last['id']}, 201);
      case ('POST', '/api/accounts/credit-card-repayment'):
        return _repay(body);
      case ('POST', '/api/transactions/transfer'):
        return _transfer(body);
      case ('GET', '/api/exchange-rates'):
        return reply(_rateBook());
      case ('POST', '/api/exchange-rates/refresh'):
        return reply({..._rateBook(), 'message': '已更新 2 筆匯率'});
      case ('PUT', '/api/exchange-rates/settings'):
        settings = {...settings, 'autoUpdate': body['autoUpdate']};
        return reply({'success': true, 'settings': settings});
    }
    final parts = path.split('/');
    if (path.startsWith('/api/exchange-rates/')) {
      if (method == 'PUT') {
        rates[parts.last] = body['rateToTwd'];
        return reply({'currency': parts.last});
      }
      return rates.remove(parts.last) == null
          ? reply({'error': '匯率不存在'}, 404)
          : reply({'ok': true});
    }
    if (path.startsWith('/api/credit-card-repayment-summaries/')) {
      return reply(summaries[parts.last]!);
    }
    if (path.startsWith('/api/transactions/')) {
      final row = rows.where((r) => r['id'] == parts.last).firstOrNull;
      return row == null
          ? reply({'error': '找不到交易'}, 404)
          : reply({...row, 'attachments': <Object>[]});
    }
    if (path.startsWith('/api/accounts/')) {
      final found = accounts.where((a) => a['id'] == parts[3]).firstOrNull;
      if (found == null) return reply({'error': '找不到帳戶'}, 404);
      return _account(method, found, parts.skip(4).firstOrNull, body);
    }
    return reply({'error': '沒有這個路徑 $path'}, 404);
  }

  http.Response _account(String method, Json found, String? part, Json body) {
    final id = found['id'];
    final used = rows.where((r) => r['accountId'] == id).length;
    switch ((method, part)) {
      case ('GET', null):
        return reply({...found, 'referenceCount': used});
      case ('GET', 'history'):
        if (!hasHistory) return reply({'error': 'Not Found'}, 404);
        return reply({
          'currency': found['currency'],
          'points': [
            for (var month = 1; month <= 12; month++)
              {
                'date':
                    '2026-${'$month'.padLeft(2, '0')}-'
                    '${month == 12 ? 24 : DateTime(2026, month + 1, 0).day}',
                'balance': month == 12
                    ? found['balance']
                    : (found['balance'] as num) *
                          (.55 + month * .03 + (month % 3) * .09),
              },
          ],
        });
      case ('GET', 'cycles'):
        return reply({
          'cycles': [
            for (var i = 0; i < 12; i++)
              {
                'start': _day(DateTime(2026, 12 - i, 6)),
                'end': _day(DateTime(2027, 1 - i, 5)),
                'current': i == 0,
                'spending': i == 0 ? 3280 : 14200 - i * 730,
                'payment': i == 0
                    ? 0
                    : i == 1
                    ? 5030
                    : 14200 - i * 730,
              },
          ],
        });
      case ('GET', 'repayment-cards'):
        final cards = _payable(id);
        return reply({
          'cards': cards,
          'totalDebt': cards.fold<int>(0, (sum, c) => sum + c['debt'] as int),
          'minTotalAmount': cards.length,
        });
    }
    if (body['expectedUpdatedAt'] case final version?
        when version != found['updatedAt']) {
      return reply({'error': 'VersionConflict', 'message': '資料已變更'}, 409);
    }
    if (method == 'DELETE') {
      if (used > 0) return reply({'message': '仍有交易使用此帳戶'}, 422);
      accounts = accounts.where((a) => a['id'] != id).toList();
      return reply({'ok': true});
    }
    accounts = [
      for (final a in accounts)
        a['id'] == id
            ? {
                ...a,
                ...body..remove('expectedUpdatedAt'),
                'updatedAt': (a['updatedAt'] as num) + 1,
              }
            : a,
    ];
    return reply({'ok': true});
  }

  static String _day(DateTime day) => LedgerDate.ymd(day);

  List<Json> _payable(Object? bank) => [
    for (final a in accounts)
      if (a['category'] == 'credit_card' &&
          a['linkedBankId'] == bank &&
          a['balance'] < 0)
        {
          'id': a['id'],
          'name': a['name'],
          'currency': a['currency'],
          'debt': (-(a['balance'] as num) * (_rates[a['currency']] ?? 1))
              .round(),
          'debtInCardCurrency': -(a['balance'] as num),
        },
  ];

  /// 帶識別碼時，同一個只記一次，再送就回第一次的結果。[oldRepay] 是還不認得它的伺服器。
  http.Response _repay(Json body) {
    final ref = body['clientRef'];
    if (oldRepay || ref == null) return reply(_repayOnce(body));
    final first = _repaid[ref];
    if (first != null) return reply({...first, 'inserted': false});
    return reply({..._repaid[ref] = _repayOnce(body), 'inserted': true});
  }

  final _repaid = <Object?, Json>{};
  bool oldRepay = false;

  Json _repayOnce(Json body) {
    final cards = _payable(body['fromAccountId']);
    final total = body['totalAmount'] as int;
    final parts = allocateRepayment(total, [
      for (final c in cards) AllocationCard(id: c['id'], debt: c['debt']),
    ]);
    final id = 'summary-${summaries.length + 1}';
    final lines = [
      for (final (i, c) in cards.indexed)
        {
          'cardId': c['id'],
          'cardName': c['name'],
          'cardCurrency': c['currency'],
          'amount': parts[i].amount,
          'amountInCardCurrency':
              parts[i].amount / (_rates[c['currency']] ?? 1),
          'status': 'intact',
        },
    ];
    summaries[id] = {
      'id': id,
      'date': body['date'],
      'fromAccount': {'name': '薪轉戶', 'currency': 'TWD'},
      'totalAmount': total,
      'allocations': lines,
    };
    accounts = [
      for (final a in accounts)
        if (lines.where((l) => l['cardId'] == a['id']).firstOrNull
            case final line?)
          {
            ...a,
            'balance':
                (a['balance'] as num) + (line['amountInCardCurrency'] as num),
          }
        else if (a['id'] == body['fromAccountId'])
          {...a, 'balance': (a['balance'] as num) - total}
        else
          a,
    ];
    rows = [
      tx(id, body['date'], total, '', body['fromAccountId'], '', {
        'type': 'transfer_out',
        'repaymentSummaryId': id,
      }),
      ...rows,
    ];
    return {
      'ok': true,
      'summaryId': id,
      'allocations': [
        for (final line in lines)
          {...line, 'balanceAfter': byId('${line['cardId']}')['balance']},
      ],
    };
  }

  /// 同幣別才能轉，同一個識別碼只記一次。
  http.Response _transfer(Json body) {
    final (from, to) = (byId(body['fromId']), byId(body['toId']));
    if (from['currency'] != to['currency']) {
      return reply({'message': '跨幣別請分開記一筆支出 + 一筆收入'}, 422);
    }
    final amount = body['amount'] as num;
    if (transfers.add(body['clientRef'])) {
      num cents(num value) => (value * 100).round() / 100;
      from['balance'] = cents(from['balance'] - amount);
      to['balance'] = cents(to['balance'] + amount);
    }
    return reply({
      'ok': true,
      'transferOut': {'id': 'out'},
      'transferIn': {'id': 'in'},
    }, 201);
  }

  Json _rateBook() => {
    'rates': [
      {'currency': 'TWD', 'rateToTwd': 1},
      for (final MapEntry(:key, :value) in rates.entries)
        {'currency': key, 'rateToTwd': value},
    ],
    'settings': settings,
  };

  http.Response _transactions(Json query) {
    final found = [
      for (final row in rows)
        if ((query['accountId'] == null ||
                row['accountId'] == query['accountId']) &&
            '${row['date']}'.compareTo(query['dateFrom'] ?? '') >= 0 &&
            '${row['date']}'.compareTo(query['dateTo'] ?? '9999') <= 0)
          row,
    ];
    final limit = int.parse(query['limit'] ?? '20');
    return reply({
      'data': found.take(limit).toList(),
      'total': found.length,
      'page': 1,
      'totalPages': 1,
      if (query['summary'] == '1')
        'summary': {
          'income': 0,
          'expense': 0,
          'net': 0,
          'days': <String, Object>{},
        },
    });
  }

  Future<void> install({bool readOnly = false}) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    OfflineDraftStore.overrideBackend = {};
    await ApiClient.instance.setActiveLedgerId(
      'personal:fixture',
      readOnly: readOnly,
    );
    LedgerClock.reset();
    LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 6, 32);
    txTodayOverride = DateTime(2026, 12, 24);
    ApiClient.testClientFactory = () => MockClient((request) async {
      requests.add(request);
      if (down) throw const SocketException('offline');
      if (override?.call(request) case final answer?) return answer;
      final answer = _answer(request);
      await hold?.call(request);
      return loseReply.contains('${request.method} ${request.url.path}')
          ? reply({'error': 'gateway timeout'}, 504)
          : answer;
    });
    await LedgerClock.refresh();
    requests.clear();
    addTearDown(() async {
      ApiClient.testClientFactory = null;
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
      txTodayOverride = null;
      OfflineDraftStore.overrideBackend = null;
      ConnectivityService.instance.isOnline.value = true;
      await setAmountsHidden(false);
      await ApiClient.instance.clearActiveLedger();
    });
  }
}
