import 'package:flutter/foundation.dart';

import '../../ledger_clock.dart';
import 'exact.dart';
import 'invest_models.dart';
import 'number_input.dart';
import 'record_data.dart';
import 'trade_math.dart';

enum DividendProblem { stock, records, amount, account, reinvest }

/// 記股利的內容。
class DividendForm extends ChangeNotifier {
  DividendForm(this.data, {Holding? stock, this.editing})
    : _stockId = editing?.stockId ?? stock?.id ?? '',
      _picked = editing?.day {
    if (editing case final d?) {
      if (d.cash > 0) cash.fill(d.cash);
      if (d.shares > 0) shares.fill(d.shares);
      reinvest = d.reinvest;
      if (d.reinvestShares > 0) reinvestShares.fill(d.reinvestShares);
      if (d.reinvestPrice > 0) reinvestPrice.fill(d.reinvestPrice);
      note = d.note;
      accountId = d.accountId;
      _accountPicked = true;
    }
    _followStock();
    for (final input in inputs) {
      input.addListener(_typed);
    }
    _original = _content;
    data.addListener(_onData);
    _onData();
  }

  final RecordData data;
  final StockDividend? editing;

  final cash = NumberInput();
  final shares = NumberInput();
  final reinvestShares = NumberInput();
  final reinvestPrice = NumberInput(decimals: 4);
  late final inputs = [cash, shares, reinvestShares, reinvestPrice];
  late NumberInput _active = editing != null && editing!.cash <= 0
      ? shares
      : cash;
  NumberInput get active => _active;

  String _stockId;
  DateTime? _picked;
  String accountId = '';
  bool _accountPicked = false;
  String note = '';
  bool reinvest = false;
  DividendProblem? problem;

  @override
  void dispose() {
    data.removeListener(_onData);
    for (final input in inputs) {
      input.dispose();
    }
    super.dispose();
  }

  bool get isEdit => editing != null;
  String get stockId => _stockId;
  Holding? get stock => data.stock(_stockId);
  String get currency => stock?.currency ?? editing?.currency ?? 'TWD';
  DateTime get day => _picked ?? LedgerClock.today();
  String get date => LedgerDate.ymd(day);
  InvestAccount? get account =>
      data.accounts?.where((a) => a.id == accountId).firstOrNull;

  /// 發放日還沒到。
  bool get waiting => day.isAfter(LedgerClock.today());

  void activate(NumberInput input) {
    _active = input;
    notifyListeners();
  }

  void setStock(String id) {
    if (id == _stockId) return;
    _stockId = id;
    if (!_accountPicked) accountId = '';
    _followStock();
    _onData();
    _solved(DividendProblem.stock);
  }

  void setDate(DateTime date) {
    _picked = date;
    notifyListeners();
  }

  void setAccount(String id) {
    accountId = id;
    _accountPicked = true;
    _solved(DividendProblem.account);
  }

  void setNote(String text) {
    note = text;
    notifyListeners();
  }

  void setReinvest(bool on) {
    reinvest = on;
    _active = on ? reinvestShares : cash;
    _solved(DividendProblem.reinvest);
  }

  void _typed() {
    if (problem != null && inputs.every((i) => i.problem == null)) {
      problem = null;
    }
    notifyListeners();
  }

  void _solved(DividendProblem solved) {
    if (problem == solved) problem = null;
    notifyListeners();
  }

  void _followStock() {
    final foreign = currency != 'TWD';
    cash.decimals = foreign ? 2 : 0;
    shares.decimals = reinvestShares.decimals = foreign ? 6 : 0;
  }

  void _onData() {
    final records = data.recordsOf(_stockId);
    if (!_accountPicked && records != null && data.accounts != null) {
      // 先看上次股利入到哪裡，沒有再看買賣用的帳戶。
      accountId = data.usualAccount([
        for (final d in records.dividends)
          if (d.accountId.isNotEmpty) d.accountId,
        for (final t in records.trades)
          if (t.accountId.isNotEmpty) t.accountId,
      ]);
    }
    notifyListeners();
  }

  /// 那天有幾股，讓人核對發的金額對不對。
  num? get heldShares {
    final records = data.recordsOf(_stockId);
    if (records == null) return null;
    return TradeBook(records.trades, records.dividends).sharesAt(date).toNum();
  }

  /// 平均每股發多少。
  num? get perShare => switch ((heldShares, cash.value)) {
    (final held?, final cash?) when held > 0 && !isEdit =>
      (Exact.of(cash) / Exact.of(held)).toNum(),
    _ => null,
  };

  DividendProblem? check() {
    problem = stock == null && editing == null
        ? DividendProblem.stock
        : cash.broken || shares.broken || !_positive(cash) && !_positive(shares)
        ? DividendProblem.amount
        : reinvest && !_reinvestable
        ? DividendProblem.reinvest
        // 帳戶還沒讀到時沒得選，不能怪使用者沒選。
        : !data.ready(_stockId)
        ? DividendProblem.records
        : _positive(cash) && accountId.isEmpty
        ? DividendProblem.account
        : null;
    if (problem == DividendProblem.amount) _active = cash;
    if (problem == DividendProblem.reinvest) _active = reinvestShares;
    notifyListeners();
    return problem;
  }

  static bool _positive(NumberInput input) => input.value != null;

  /// 再投資要有股數和價格，而且不能超過這次的現金股利。
  bool get _reinvestable => switch ((
    reinvestShares.value,
    reinvestPrice.value,
    cash.value,
  )) {
    (final count?, final price?, final cash?) =>
      Exact.of(count) * Exact.of(price) <= Exact.of(cash),
    _ => false,
  };

  Json body() => {
    'stockId': _stockId,
    'date': date,
    'cashDividend': cash.value ?? 0,
    'stockDividendShares': shares.value ?? 0,
    'accountId': accountId,
    'note': note.trim(),
    'reinvest': reinvest,
    'reinvestShares': reinvest ? reinvestShares.value : 0,
    'reinvestPrice': reinvest ? reinvestPrice.value : 0,
  };

  static bool same(StockDividend d, Json body) =>
      d.stockId == body['stockId'] &&
      d.date == body['date'] &&
      sameNumber(d.cash, body['cashDividend'] as num) &&
      sameNumber(d.shares, body['stockDividendShares'] as num) &&
      d.accountId == body['accountId'] &&
      d.note.trim() == body['note'] &&
      d.reinvest == body['reinvest'];

  Future<String?> find(Json body, Set<String> known) async {
    final rows = await data.freshDividends(body['stockId'] as String);
    return rows
        .where((d) => !known.contains(d.id) && same(d, body))
        .firstOrNull
        ?.id;
  }

  Set<String> get known => {
    for (final d
        in data.recordsOf(_stockId)?.dividends ?? const <StockDividend>[])
      d.id,
  };

  late final String _original;
  bool get dirty => _content != _original;

  String get _content => [
    _stockId,
    _picked == null ? '' : date,
    for (final input in inputs) input.amount.encode(),
    if (_accountPicked) accountId,
    note,
    reinvest,
  ].join('\n');
}
