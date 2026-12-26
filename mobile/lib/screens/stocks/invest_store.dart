import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../../ledger_changes.dart';
import '../../ledger_clock.dart';
import '../../offline/connectivity_service.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../add/plain_error.dart';
import 'invest_models.dart';
import 'invest_text.dart';
import 'record_saver.dart';
import 'recurring_plan.dart';
import 'trade_math.dart';

/// 自己讀取的一塊資料。讀不到時留著上次的內容，並記下原因。
class InvestSection<T> {
  InvestSection(this._fetch);

  final Future<T> Function() _fetch;
  T? data;
  Object? error;
  bool loading = false;
  int _request = 0;

  /// [data] 是哪一本帳的。換帳本時，還沒讀到新的以前，畫面上仍是上一本。
  String ledgerId = '';

  /// 有人看過才需要更新。
  bool get wanted => _request > 0;

  /// [quiet] 給畫面正在建立的時候用，那時不能通知重畫。
  Future<void> load(VoidCallback changed, {bool quiet = false}) async {
    final request = ++_request;
    final ledger = ApiClient.instance.requestLedgerId;
    loading = true;
    if (!quiet) changed();
    try {
      final next = await _fetch();
      // 比較慢的舊回應不能蓋掉新的。
      if (request != _request) return;
      data = next;
      ledgerId = ledger;
      error = null;
    } catch (failure) {
      if (request != _request) return;
      error = failure;
    }
    loading = false;
    changed();
  }

  /// 剛改過帳，先把 [data] 換成 [next]。還在路上的是改以前的內容，不能再放回來；
  /// 之後 [ledgerRevision] 會通知重讀。
  void replace(T next) {
    _request++;
    data = next;
    loading = false;
  }
}

/// 投資區共用的資料。每一塊第一次要看時才讀，帳目變了就把看過的重讀。
class InvestStore extends ChangeNotifier {
  final _api = ApiClient.instance;
  bool _disposed = false;

  late final portfolio = InvestSection(
    () async => Portfolio.fromJson(await _api.stocks()),
  );
  late final trades = InvestSection(
    () async => jsonRows(await _api.stockTransactions(), StockTrade.fromJson),
  );
  late final dividends = InvestSection(
    () async => jsonRows(await _api.stockDividends(), StockDividend.fromJson),
  );
  late final sales = InvestSection(
    () async => jsonRows(await _api.stockRealized(), StockSale.fromJson),
  );
  late final plans = InvestSection(
    () async => jsonRows(await _api.stockRecurring(), RecurringPlan.fromJson),
  );
  late final accounts = InvestSection(
    () async => jsonRows(await _api.accounts(), InvestAccount.fromJson),
  );
  late final settings = InvestSection(
    () async => FeeSettings.fromJson(await _api.stockSettings()),
  );

  late final _all = [
    portfolio,
    trades,
    dividends,
    sales,
    plans,
    accounts,
    settings,
  ];

  bool get readOnly => _api.activeLedgerReadOnly;
  DateTime get today => LedgerClock.today();

  void start() {
    ledgerRevision.addListener(refresh);
    LedgerClock.day.addListener(_changed);
    ConnectivityService.instance.isOnline.addListener(_onOnline);
    need([portfolio]);
  }

  @override
  void dispose() {
    _disposed = true;
    _dayTimer?.cancel();
    ledgerRevision.removeListener(refresh);
    LedgerClock.day.removeListener(_changed);
    ConnectivityService.instance.isOnline.removeListener(_onOnline);
    super.dispose();
  }

  void _changed() {
    if (_disposed) return;
    _waitForDay();
    notifyListeners();
  }

  // ── 等今天的漲跌 ───────────────────────────────────────────

  /// 伺服器還在查漲跌時，每次隔幾秒再讀。伺服器大約兩秒查一檔，全部加起來夠查
  /// 五十檔。和網頁的 `useDayWait.ts` 相同。
  static const _dayWaits = [3, 4, 6, 8, 10, 15, 15, 15, 20, 20, 20];
  Timer? _dayTimer;
  int _dayTries = 0;

  /// 還在等今天的漲跌。等太久就不再等。
  bool get askingDay =>
      (portfolio.data?.dayPending ?? false) && _dayTries < _dayWaits.length;

  void _waitForDay() {
    if (!(portfolio.data?.dayPending ?? false)) {
      _dayTimer?.cancel();
      _dayTries = 0;
      return;
    }
    if (portfolio.loading || !askingDay || (_dayTimer?.isActive ?? false)) {
      return;
    }
    _dayTimer = Timer(Duration(seconds: _dayWaits[_dayTries]), () {
      _dayTries++;
      unawaited(portfolio.load(_changed));
    });
  }

  /// 恢復連線時，把沒有讀到的再讀一次。
  void _onOnline() {
    if (!ConnectivityService.instance.online) return;
    for (final section in _all) {
      if (section.error != null) unawaited(section.load(_changed));
    }
  }

  /// 確定這幾塊讀過或正在讀。
  void need(List<InvestSection<Object?>> sections) {
    for (final section in sections) {
      if (!section.wanted) unawaited(section.load(_changed, quiet: true));
    }
  }

  /// 把看過的都重讀，畫面上的內容先留著。
  Future<void> refresh() => Future.wait([
    for (final section in _all)
      if (section.wanted) section.load(_changed),
  ]);

  Future<void> retry(List<InvestSection<Object?>> sections) =>
      Future.wait([for (final section in sections) section.load(_changed)]);

  // ── 自動同步股利 ───────────────────────────────────────────

  bool _syncing = false;
  bool get syncing => _syncing;

  /// 上次同步時跳過、要自己確認的，伺服器寫好的說明。
  List<String> dividendReviews = const [];

  /// 向證交所查持有期間的股利並記下來。要好幾秒到幾分鐘，換分頁也會繼續。
  Future<({String message, bool wrong})?> syncDividends() async {
    if (_syncing) return null;
    _syncing = true;
    _changed();
    try {
      final json = await _api.syncStockDividends();
      dividendReviews = [
        for (final e in json['errors'] is List ? json['errors'] as List : [])
          '$e',
      ];
      final synced = jsonNumber(json['synced']) ?? 0;
      final note = jsonText(json['message']);
      return (
        message: note.isNotEmpty
            ? note
            : synced > 0
            ? investText('Synced', {'count': synced})
            : investText('SyncedNone'),
        wrong: false,
      );
    } catch (error) {
      return (
        message: RecordSaver.refused(error)
            ? plainError(error)
            : ConnectivityService.instance.online
            // 伺服器會繼續做完，不能說沒有同步。
            ? investText('SyncUnsure')
            : investText('SaveOffline'),
        wrong: true,
      );
    } finally {
      _syncing = false;
      _changed();
    }
  }

  /// 剛刪掉的買賣馬上從清單拿掉，不等重讀。
  void dropTrades(Set<String> ids) {
    final now = trades.data;
    // 換了帳本時，正在讀的是新的那一本，不能作廢。
    if (now == null || !isSameLedger(trades.ledgerId, _api.activeLedgerId)) {
      return;
    }
    trades.replace([
      for (final t in now)
        if (!ids.contains(t.id)) t,
    ]);
    _changed();
  }

  Holding? stock(String id) => portfolio.data?.byId[id];

  List<StockTrade> tradesOf(String stockId) => [
    for (final t in trades.data ?? const <StockTrade>[])
      if (t.stockId == stockId) t,
  ];

  List<StockDividend> dividendsOf(String stockId) => [
    for (final d in dividends.data ?? const <StockDividend>[])
      if (d.stockId == stockId) d,
  ];

  String accountName(String id) =>
      accounts.data?.where((a) => a.id == id).firstOrNull?.name ?? '';
}
