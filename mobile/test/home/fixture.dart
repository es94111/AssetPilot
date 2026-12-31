// 首頁測試共用的假伺服器。數字來自示範帳號，日期固定在 2026/12/24。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_invites.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/home_cache.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../invites/invite_answers.dart' show InviteAnswers;

typedef Json = Map<String, dynamic>;

final Json _demo =
    jsonDecode(File('test/home/demo.json').readAsStringSync()) as Json;

/// 每次都是新的一份，可以直接改。
Json demo(String name) => jsonDecode(jsonEncode(_demo[name])) as Json;

Json _stock(
  String symbol,
  String name,
  num value,
  num rate, {
  String currency = 'TWD',
  num? fx = 1,
  num price = 100,
}) => {
  'id': symbol,
  'symbol': symbol,
  'name': name,
  'market': currency == 'TWD' ? 'TW' : 'US',
  'currency': currency,
  'totalShares': 1000,
  'currentPrice': price,
  'totalCost': value / (1 + rate / 100),
  'totalCostTwd': value / (1 + rate / 100),
  'marketValueTwd': value,
  'estimatedProfitTwd': value - value / (1 + rate / 100),
  'returnRate': rate,
  'fxRateToTwd': fx,
};

/// 四檔算得出來，一檔沒有股價，一檔沒有匯率。
final demoStocks = {
  'stocks': [
    _stock('0050', '元大台灣50', 412000, 24.1),
    _stock('2330', '台積電', 586000, 41.55),
    _stock('00679B', '元大美債20年', 61000, -8.2),
    _stock('AAPL', 'Apple', 114000, 12, currency: 'USD', fx: 32.1),
    _stock('6488', '環球晶', 0, 0, price: 0),
    _stock('MSFT', 'Microsoft', 13000, 5, currency: 'USD', fx: null),
  ],
  'portfolioSummary': {
    'totalMarketValue': 1173000,
    'totalCost': 895000,
    'totalPL': 278000,
    'totalReturnRate': 31.06,
  },
};

const demoGoals = [
  {
    'name': '日本旅行',
    'targetAmount': 80000,
    'contributedAmount': 52300,
    'progressPercent': 65.3,
    'remainingAmount': 27700,
    'shortfallAmount': 0,
    'daysRemaining': 98,
    'behind': false,
    'achieved': false,
    'overdue': false,
    'targetDate': '2027-04-01',
  },
  {
    'name': '緊急預備金',
    'targetAmount': 300000,
    'contributedAmount': 300000,
    'remainingAmount': 0,
    'progressPercent': 100,
    'behind': false,
    'achieved': true,
    'overdue': false,
    'targetDate': '2026-12-31',
  },
];

http.Response reply(Object? body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// 假的伺服器。改 [home]、[past] 就能換情境；[down] 是連不上。
class FakeHomeServer with InviteAnswers {
  FakeHomeServer({Json? home, Json? past})
    : home = home ?? demo('home'),
      past = past ?? demo('past');

  Json home, past;
  Json netWorth = demo('netWorth');
  bool down = false;

  /// 這些路徑回 500。
  final broken = <String>{};

  /// 確定不收的路徑和狀態碼，例如 422。
  final rejected = <String, int>{};

  /// 帳本清單。加入一本就多一本。
  List<Json> books = [];

  @override
  void addLedger(Json ledger) => books = [...books, ledger];

  /// 其他路徑的回應。
  final others = <String, Object? Function(http.Request request)>{};
  final requests = <http.Request>[];

  Iterable<http.Request> to(String path, [String method = 'GET']) =>
      requests.where((r) => r.url.path == path && r.method == method);

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    final path = request.url.path;
    if (down) throw const SocketException('offline');
    if (broken.contains(path)) return reply({'error': 'broken'}, 500);
    if (rejected[path] case final status?) {
      return reply({'error': 'refused'}, status);
    }
    if (others[path] case final other?) return reply(other(request));
    if (answerInvite(request) case final answer?) return answer;
    return switch (path) {
      '/api/home' => reply(
        request.url.queryParameters['yearMonth'] == past['yearMonth']
            ? past
            : home,
      ),
      '/api/net-worth' => reply(netWorth),
      '/api/user/settings/home' => reply(jsonDecode(request.body)),
      '/api/stocks' => reply(demoStocks),
      '/api/transactions' => reply({'data': <Object>[], 'totalPages': 0}),
      '/api/ledgers' => reply(books),
      '/api/accounts' ||
      '/api/categories' ||
      '/api/budgets' ||
      '/api/recurring' => reply(<Object>[]),
      '/api/goals' => reply(demoGoals),
      _ => reply({'error': 'unexpected $path'}, 404),
    };
  }

  /// 裝到 App 上，測試結束自動還原。
  void install() {
    SharedPreferences.setMockInitialValues({});
    HomeCache.overrideBackend = {};
    OfflineDraftStore.overrideBackend = {};
    ApiClient.testClientFactory = () => MockClient(handle);
    ConnectivityService.instance.isOnline.value = true;
    LedgerInvites.instance.clear();
    addTearDown(() async {
      LedgerInvites.instance.clear();
      ApiClient.testClientFactory = null;
      HomeCache.overrideBackend = null;
      OfflineDraftStore.overrideBackend = null;
      ConnectivityService.instance.isOnline.value = true;
      await setAmountsHidden(false);
      await ApiClient.instance.clearActiveLedger();
    });
  }
}
