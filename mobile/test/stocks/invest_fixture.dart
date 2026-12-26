// 投資區測試共用的假伺服器。數字和設計稿的示範帳本相同。
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'invest_rows.dart';

export 'invest_rows.dart';

/// 測試裡的現在：帳本時區 2026-12-24 14:32（UTC+8）。
final fixtureUtcNow = DateTime.utc(2026, 12, 24, 6, 32);

http.Response reply(Object? value, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class InvestServer {
  InvestServer({
    List<Json>? stocks,
    List<Json>? trades,
    List<Json>? dividends,
    List<Json>? sales,
    List<Json>? plans,
  }) : stocks = stocks ?? demoStocks(),
       trades = trades ?? demoTrades(),
       dividends = dividends ?? demoDividends(),
       sales = sales ?? demoSales(),
       plans = plans ?? demoPlans();

  InvestServer.empty()
    : this(stocks: [], trades: [], dividends: [], sales: [], plans: []);

  List<Json> stocks, trades, dividends, sales, plans;

  /// 蓋掉合計的欄位；值是 null 的欄位拿掉，用來當成舊的伺服器。
  Json summary = {};
  Json settings = {
    'feeRate': .001425,
    'feeDiscount': .6,
    'feeMinLot': 20,
    'feeMinOdd': 1,
    'sellTaxRateStock': .003,
    'sellTaxRateEtf': .001,
    'sellTaxRateWarrant': .001,
    'sellTaxMin': 1,
  };
  final requests = <http.Request>[];

  /// 有給時先問它，回傳 null 才照平常的方式回答。
  Future<http.Response?> Function(http.Request request)? on;
  int _ids = 0;

  Iterable<http.Request> to(String method, String path) =>
      requests.where((r) => r.method == method && r.url.path == path);

  List<Json> sent(String method, String path) => [
    for (final r in to(method, path)) jsonDecode(r.body) as Json,
  ];

  Json get portfolio {
    num sum(String key, [bool held = false]) => stocks.fold(
      0,
      (total, s) => total +
          (held && s['totalShares'] == 0 ? 0 : (s[key] as num? ?? 0)),
    );
    final day = sum('dayGainTwd');
    final value = sum('marketValueTwd', true);
    return {
      'stocks': stocks,
      'portfolioSummary': {
        'totalMarketValue': value,
        'totalDividendTwd': sum('totalDividendTwd'),
        'realizedTwd': sum('realizedPLTwd'),
        'dayChangeTwd': day,
        'dayChangePercent': value == day ? null : day / (value - day) * 100,
        'dayChangeComplete': true,
        'dayDate': '2026-12-24',
        ...summary,
      }..removeWhere((_, value) => value == null),
    };
  }

  Json _named(Json row) => {
    ...row,
    'stock_name': stocks
        .where((s) => s['id'] == row['stock_id'])
        .firstOrNull?['name'],
    'currency': stocks
        .where((s) => s['id'] == row['stock_id'])
        .firstOrNull?['currency'],
  };

  List<Json> _of(List<Json> rows, http.Request r) {
    final id = r.url.queryParameters['stockId'];
    return [
      for (final row in rows)
        if (id == null || row['stock_id'] == id) _named(row),
    ];
  }

  /// 存一筆買賣，測試「其實有存到」時也用。
  String saveTrade(Json body, [String? id]) {
    id ??= 'new-${++_ids}';
    trades
      ..removeWhere((t) => t['id'] == id)
      ..insert(
        0,
        trade(
          id,
          body['stockId'] as String,
          body['type'] as String,
          body['date'] as String,
          body['shares'] as num,
          body['price'] as num,
          fee: body['fee'] as num? ?? 20,
          tax: body['tax'] as num? ?? 0,
          account: body['accountId'] as String? ?? '',
          note: body['note'] as String? ?? '',
          at: 100 + _ids,
        )..['day_trade'] = body['dayTrade'],
      );
    return id;
  }

  /// 走勢：每個交易日一點，最後一天是現價。
  Json _history(http.Request r) {
    final id = r.url.pathSegments[2];
    final row = stocks.firstWhere((s) => s['id'] == id);
    final last = row['currentPrice'] as num;
    final from = DateTime.parse(r.url.queryParameters['from']!);
    final to = DateTime.parse(r.url.queryParameters['to']!);
    final end = DateTime(2026, 12, 24);
    final candles = <Json>[];
    for (
      var day = from;
      !day.isAfter(to) && !day.isAfter(end);
      day = DateTime(day.year, day.month, day.day + 1)
    ) {
      if (day.weekday > 5) continue;
      final ago = end.difference(day).inDays;
      final wave = [0, .8, 1.6, .9, -.4, -1.3, -.6][ago % 7] / 100;
      final drift = -ago / 365 * .28 - (ago ~/ 40 % 3) * .02;
      candles.add({
        'date': LedgerDate.ymd(day),
        'close': ago == 0
            ? last
            : num.parse((last * (1 + drift + wave)).toStringAsFixed(2)),
      });
    }
    return {'candles': candles};
  }

  Object? _answer(http.Request r) {
    final body = r.body.startsWith('{') ? jsonDecode(r.body) as Json : <String, dynamic>{};
    final parts = r.url.pathSegments;
    final id = parts.length > 2 ? parts[2] : '';
    switch ((r.method, parts.length > 1 ? parts[1] : '')) {
      case ('GET', 'stocks') when parts.last == 'history':
        return _history(r);
      case ('GET', 'stocks') when parts.last == 'quote':
        return {'status': 'ok', 'name': '聯發科', 'stockType': 'stock', 'currentPrice': 1420};
      case ('GET', 'stocks') when parts.length == 2:
        return portfolio;
      case ('GET', 'stock-transactions'):
        return _of(trades, r);
      case ('GET', 'stock-dividends'):
        return _of(dividends, r);
      case ('GET', 'stock-realized'):
        return sales;
      case ('GET', 'stock-recurring'):
        return plans;
      case ('GET', 'stock-settings'):
        return settings;
      case ('GET', 'accounts'):
        return [
          {'id': 'broker', 'name': '證券交割戶', 'currency': 'TWD', 'category': 'securities'},
          {'id': 'bank', 'name': '薪轉戶', 'currency': 'TWD', 'category': 'bank'},
        ];
      case ('GET', 'home'):
        return {'today': '2026-12-24', 'hour': 14.53};
      case ('POST', 'stock-transactions') when id == 'batch-delete':
        final before = trades.length;
        trades.removeWhere((t) => (body['ids'] as List).contains(t['id']));
        return {'deleted': before - trades.length};
      case ('POST', 'stock-transactions'):
        return {'id': saveTrade(body)};
      case ('PUT', 'stock-transactions'):
        return {'id': saveTrade(body, id)};
      case ('DELETE', 'stock-transactions'):
        trades.removeWhere((t) => t['id'] == id);
        return {'ok': true};
      case ('PATCH', 'stock-recurring'):
        final row = plans.firstWhere((p) => p['id'] == id);
        row['isActive'] = !(row['isActive'] as bool);
        return {'isActive': row['isActive']};
      case ('POST' || 'PUT' || 'DELETE', _):
        return {'id': 'new-${++_ids}', 'ok': true};
    }
    return null;
  }

  Future<void> install({bool readOnly = false}) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    LedgerClock.overrideUtcNow = () => fixtureUtcNow;
    LedgerClock.reset();
    await ApiClient.instance.setActiveLedgerId(
      'personal:fixture',
      readOnly: readOnly,
    );
    ApiClient.testClientFactory = () => MockClient((request) async {
      requests.add(request);
      final custom = await on?.call(request);
      if (custom != null) return custom;
      final answer = _answer(request);
      return answer == null
          ? reply({'error': '找不到'}, 404)
          : reply(answer, request.method == 'POST' ? 201 : 200);
    });
    await LedgerClock.refresh();
    LedgerClock.tick();
    addTearDown(() async {
      ApiClient.testClientFactory = null;
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
      ConnectivityService.instance.isOnline.value = true;
      await ApiClient.instance.clearActiveLedger();
    });
  }
}
