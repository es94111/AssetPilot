import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../add/ledger_pin.dart';
import 'invest_models.dart';
import 'trade_math.dart';

/// 一檔股票目前的紀錄。
typedef StockRecords = ({
  String stockId,
  List<StockTrade> trades,
  List<StockDividend> dividends,
});

/// 表單需要的資料。帳本在打開的那一刻固定，讀和寫都只對那一本。
class RecordData extends ChangeNotifier {
  RecordData(this.pin, {this._stocks = const []});

  final LedgerPin pin;
  final _api = ApiClient.instance;

  List<Holding> _stocks;
  List<Holding> get stocks => _stocks;

  List<InvestAccount>? accounts;

  /// 讀不到費率時只是不能先估，伺服器存的時候仍然會算。
  FeeSettings? settings;

  StockRecords? _records;
  String _wanted = '';
  bool _disposed = false;

  /// 帳戶或紀錄沒有讀到。
  bool failed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Holding? stock(String id) => _stocks.where((s) => s.id == id).firstOrNull;

  StockRecords? recordsOf(String stockId) =>
      _records?.stockId == stockId ? _records : null;

  /// 帳戶和這檔股票的紀錄都讀到了。還沒有就不能存：分不出有沒有重複，
  /// 也會存成沒有帳戶。
  bool ready(String stockId) => accounts != null && recordsOf(stockId) != null;

  /// 讀還沒有的資料。[stockId] 是表單上選的那一檔。
  Future<void> load(String stockId) async {
    _wanted = stockId;
    failed = false;
    _changed();
    await Future.wait([
      if (accounts == null)
        _read(_api.accounts, (rows) {
          accounts = jsonRows(rows, InvestAccount.fromJson);
        }),
      if (settings == null)
        _read(_api.stockSettings, (json) {
          settings = FeeSettings.fromJson(json);
        }, needed: false),
      if (stockId.isNotEmpty && recordsOf(stockId) == null) reload(stockId),
    ]);
  }

  /// 重新讀一檔股票的紀錄，回傳有沒有讀到。
  Future<bool> reload(String stockId) async {
    try {
      final (trades, dividends) = await pin.run(
        () => (
          _api.stockTransactions(stockId: stockId),
          _api.stockDividends(stockId: stockId),
        ).wait,
      );
      if (_wanted != stockId) return false;
      _records = (
        stockId: stockId,
        // 舊的伺服器會忽略篩選，回傳全部。
        trades: jsonRows(trades, StockTrade.fromJson)
            .where((t) => t.stockId == stockId)
            .toList(),
        dividends: jsonRows(dividends, StockDividend.fromJson)
            .where((d) => d.stockId == stockId)
            .toList(),
      );
      _changed();
      return true;
    } catch (_) {
      if (_wanted == stockId) failed = true;
      _changed();
      return false;
    }
  }

  Future<void> _read<T>(
    Future<T> Function() fetch,
    void Function(T value) keep, {
    bool needed = true,
  }) async {
    try {
      keep(await pin.run(fetch));
    } catch (_) {
      if (needed) failed = true;
    }
    _changed();
  }

  /// 剛新增了一檔股票，重新讀清單。
  Future<void> reloadStocks() => _read(_api.stocks, (json) {
    _stocks = Portfolio.fromJson(json).stocks;
  });

  /// 直接向伺服器查最新的買賣，確認有沒有存到。
  Future<List<StockTrade>> freshTrades(String stockId) async => jsonRows(
    await _api.stockTransactions(stockId: stockId),
    StockTrade.fromJson,
  );

  Future<List<StockDividend>> freshDividends(String stockId) async => jsonRows(
    await _api.stockDividends(stockId: stockId),
    StockDividend.fromJson,
  );

  /// 預設的帳戶：這檔股票上次用的；從來沒記過時，用唯一的一個證券帳戶。
  /// 都沒有就不猜。[used] 新的在前。
  String usualAccount(Iterable<String> used) {
    final all = accounts ?? const <InvestAccount>[];
    for (final id in used) {
      if (all.any((a) => a.id == id)) return id;
    }
    final brokers = all.where((a) => a.securities).toList();
    return used.isEmpty && brokers.length == 1 ? brokers.single.id : '';
  }
}

/// 伺服器存的小數可能在最後幾位有出入。
bool sameNumber(num a, num b) => (a - b).abs() < 1e-6;
