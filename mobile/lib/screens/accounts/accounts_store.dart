import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;

import '../../api_client.dart';
import '../../ledger_changes.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../offline/connectivity_service.dart';
import '../home/home_data.dart';
import '../transactions/tx_refs.dart';
import 'account_arrangement.dart';

/// 帳戶頁的資料。總資產用首頁的同一個來源，兩頁的數字才會一樣。
///
/// 帳戶與總資產分開讀，一個讀不到時另一個照樣顯示。
class AccountsStore extends ChangeNotifier {
  AccountsStore() {
    ledgerRevision.addListener(_onRevision);
    LedgerClock.day.addListener(_onDay);
    _online.addListener(catchUp);
  }

  final _api = ApiClient.instance;
  final _online = ConnectivityService.instance.isOnline;

  List<Account>? accounts;

  /// 帳戶怎麼排，存在這台裝置。
  AccountArrangement arrangement = const AccountArrangement();
  String? _arrangedFor;
  HomeWorth? worth;
  List<Category> _categories = const [];

  /// 最近一次讀取的錯誤。有舊資料時先顯示舊的，再說明更新失敗。
  Object? error;
  Object? worthError;
  bool loading = false;
  DateTime? savedAt;

  /// 手上的資料屬於哪本帳。
  String ledgerId = ApiClient.instance.activeLedgerId;

  int _request = 0;
  int _seen = ledgerChanges.value;
  bool _closed = false;

  DateTime get today => LedgerClock.today();

  /// 沒有匯率、沒算進總資產的幣別。總資產還沒讀到時是 null。
  List<String>? get missingRates => worth?.missingRates;

  /// 畫面上有上次的資料，但這次沒讀到新的。
  bool get stale =>
      (error != null && accounts != null) ||
      (worthError != null && worth != null);

  Account? byId(String id) =>
      accounts?.where((account) => account.id == id).firstOrNull;

  List<Account> get banks => [
    for (final account in accounts ?? const <Account>[])
      if (account.isBankAccount) account,
  ];

  /// 欠款的信用卡，可以記錄還款的。
  List<Account> get owing => [
    for (final account in accounts ?? const <Account>[])
      if (account.category == 'credit_card' && account.balance < 0) account,
  ];

  TxRefs get refs =>
      TxRefs(accounts: accounts ?? const [], categories: _categories);

  /// 請求都送到手上資料的那本帳，就算 App 剛換到別本。
  final _session = ApiClient.instance.captureSession();

  T run<T>(T Function() action) =>
      _api.inLedger(ledgerId, action, session: _session);

  Future<bool> load() async {
    final request = ++_request;
    _seen = ledgerChanges.value;
    if (ledgerId != _api.activeLedgerId) {
      ledgerId = _api.activeLedgerId;
      accounts = null;
      worth = null;
      _categories = const [];
      savedAt = null;
      error = null;
      worthError = null;
    }
    loading = true;
    _tell();
    if (_arrangedFor != ledgerId) unawaited(_loadArrangement(ledgerId));
    // 比較慢的舊回應不能蓋掉新的。
    bool fresh() => !_closed && request == _request;
    final done = await Future.wait([
      _read(fresh, _loadAccounts, (e) => error = e),
      _read(fresh, _loadWorth, (e) => worthError = e),
      if (_categories.isEmpty) _loadCategories(fresh),
    ]);
    if (!fresh()) return true;
    loading = false;
    _tell();
    return done.take(2).every((ok) => ok);
  }

  Future<bool> _read(
    bool Function() fresh,
    Future<VoidCallback> Function() read,
    void Function(Object? error) mark,
  ) async {
    try {
      final apply = await run(read);
      if (!fresh()) return true;
      apply();
      mark(null);
      _tell();
      return true;
    } catch (e) {
      if (!fresh()) return true;
      mark(e);
      _tell();
      return false;
    }
  }

  Future<VoidCallback> _loadAccounts() async {
    final rows = parseAccounts(await _api.accounts());
    return () {
      accounts = rows;
      savedAt = DateTime.now();
    };
  }

  Future<VoidCallback> _loadWorth() async {
    final json = await _api.home();
    final next = HomeWorth.fromJson(
      (json['netWorth'] as Map).cast<String, dynamic>(),
    );
    final ledger = _api.requestLedgerId;
    return () {
      worth = next;
      unawaited(LedgerClock.learn(json, ledgerId: ledger));
    };
  }

  /// 只用來寫交易的分類名稱，讀不到就先不寫。
  Future<bool> _loadCategories(bool Function() fresh) async {
    try {
      final rows = await run(_api.categories);
      if (fresh()) {
        _categories = [
          for (final row in rows.whereType<Map>())
            Category.fromJson(row.cast<String, dynamic>()),
        ];
        _tell();
      }
    } catch (_) {}
    return true;
  }

  Future<void> _loadArrangement(String id) async {
    _arrangedFor = id;
    final saved = await AccountArrangement.load(id);
    if (_closed || _arrangedFor != id) return;
    arrangement = saved;
    _tell();
  }

  /// 換順序，馬上套用並記在這台裝置。
  void arrange(AccountArrangement next) {
    arrangement = next;
    _tell();
    unawaited(next.save(ledgerId));
  }

  void _onRevision() {
    if (_seen != ledgerChanges.value) unawaited(load());
  }

  // 過了一天，結帳日與本期消費都可能不同。可能正在建立畫面，所以晚一點再讀。
  void _onDay() => scheduleMicrotask(() {
    if (!_closed) unawaited(load());
  });

  /// 上次沒讀到，現在連得上了。
  void catchUp() {
    if ((error != null || worthError != null) && !loading && _online.value) {
      unawaited(load());
    }
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    ledgerRevision.removeListener(_onRevision);
    LedgerClock.day.removeListener(_onDay);
    _online.removeListener(catchUp);
    super.dispose();
  }
}

extension on Account {
  bool get isBankAccount => category == 'bank';
}

List<Account> parseAccounts(List<dynamic> rows) => [
  for (final row in rows.whereType<Map>())
    Account.fromJson(row.cast<String, dynamic>()),
];
