import 'package:flutter/foundation.dart';

import '../../ledger_clock.dart';
import 'exact.dart';
import 'invest_models.dart';
import 'number_input.dart';
import 'record_data.dart';
import 'trade_math.dart';

enum TradeProblem { stock, records, shares, price, fee, tax, tooMany }

/// 記買進、記賣出的內容與試算。
class TradeForm extends ChangeNotifier {
  TradeForm(this.data, {Holding? stock, this.editing, bool sell = false})
    : _stockId = editing?.stockId ?? stock?.id ?? '',
      _sell = editing?.sell ?? sell,
      _picked = editing?.day {
    if (editing case final t?) {
      shares.fill(t.shares);
      price.fill(t.price);
      // 先照原本的，確定是自動算的才改成自動。
      fee.fill(t.fee);
      if (t.sell) tax.fill(t.tax);
      note = t.note;
      accountId = t.accountId;
      _accountPicked = true;
      dayTrade = t.dayTrade;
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
  final StockTrade? editing;

  final shares = NumberInput();
  final price = NumberInput(decimals: 4);

  /// 手續費與稅空白時是自動計算。
  final fee = NumberInput();
  final tax = NumberInput();

  late final inputs = [shares, price, fee, tax];
  late NumberInput _active = shares;
  NumberInput get active => _active;

  String _stockId;
  bool _sell;
  DateTime? _picked;
  String accountId = '';
  bool _accountPicked = false;
  String note = '';
  bool dayTrade = false;
  TradeProblem? problem;
  bool _costsRead = false;
  TradeBook? _book;
  StockRecords? _bookOf;

  @override
  void dispose() {
    data.removeListener(_onData);
    for (final input in inputs) {
      input.dispose();
    }
    super.dispose();
  }

  // ── 內容 ───────────────────────────────────────────────────

  bool get isEdit => editing != null;
  bool get sell => _sell;
  Holding? get stock => data.stock(_stockId);
  String get stockId => _stockId;
  bool get us => stock?.us ?? (editing != null && editing!.currency != 'TWD');
  String get currency => stock?.currency ?? editing?.currency ?? 'TWD';

  /// 沒有選過日期時跟著帳本的今天，過了半夜也對。
  DateTime get day => _picked ?? LedgerClock.today();
  String get date => LedgerDate.ymd(day);

  InvestAccount? get account =>
      data.accounts?.where((a) => a.id == accountId).firstOrNull;

  void activate(NumberInput input) {
    _active = input;
    notifyListeners();
  }

  void setSell(bool sell) {
    if (sell == _sell) return;
    _sell = sell;
    if (!sell && _active == tax) _active = shares;
    _solved(TradeProblem.tooMany);
  }

  void setStock(String id) {
    if (id == _stockId) return;
    _stockId = id;
    if (!_accountPicked) accountId = '';
    // 價格是上一檔的，不能留著。
    price.clearAmount();
    _followStock();
    _onData();
    _solved(TradeProblem.stock);
  }

  void setDate(DateTime date) {
    _picked = date;
    _solved(TradeProblem.tooMany);
  }

  void setAccount(String id) {
    accountId = id;
    _accountPicked = true;
    notifyListeners();
  }

  void setNote(String text) {
    note = text;
    notifyListeners();
  }

  void setDayTrade(bool on) {
    dayTrade = on;
    notifyListeners();
  }

  void _typed() {
    if (problem != null && inputs.every((i) => i.problem == null)) {
      problem = null;
    }
    notifyListeners();
  }

  void _solved(TradeProblem solved) {
    if (problem == solved) problem = null;
    notifyListeners();
  }

  /// 台股只有整數股、手續費到元；美股可以買零點幾股。
  void _followStock() {
    shares.decimals = us ? 6 : 0;
    fee.decimals = tax.decimals = us ? 2 : 0;
  }

  void _onData() {
    final records = data.recordsOf(_stockId);
    if (records != _bookOf) {
      _bookOf = records;
      _book = records == null
          ? null
          : TradeBook(
              records.trades,
              records.dividends,
              skip: editing?.id ?? '',
            );
    }
    if (!_accountPicked && records != null && data.accounts != null) {
      accountId = data.usualAccount([
        for (final t in records.trades)
          if (t.accountId.isNotEmpty) t.accountId,
      ]);
    }
    _readCosts();
    notifyListeners();
  }

  /// 編輯時，原本的手續費和稅如果就是自動算出來的，改股數時要跟著變；
  /// 不一樣就是自己填過的，要留著。
  void _readCosts() {
    final t = editing;
    if (t == null || _costsRead || data.settings == null || stock == null) {
      return;
    }
    _costsRead = true;
    final untouched = !dirty;
    final (autoFee, autoTax) = _auto(
      Exact.of(t.shares),
      Exact.of(t.price),
      t.date,
      t.dayTrade,
    );
    if (autoFee == Exact.of(t.fee)) fee.clearAmount();
    if (t.sell && autoTax == Exact.of(t.tax)) tax.clearAmount();
    if (untouched) _original = _content;
  }

  // ── 試算 ───────────────────────────────────────────────────

  Exact? get _shares => _exact(shares.value);

  /// 編輯單價本來就是 0 的買進時，價格可以是 0。
  Exact? get _price => editing?.price == 0 && !sell
      ? _exact(price.isEmpty ? 0 : price.valueOrZero)
      : _exact(price.value);

  static Exact? _exact(num? value) => value == null ? null : Exact.of(value);

  (Exact, Exact) _auto(Exact shares, Exact price, String date, bool dayTrade) {
    final settings = data.settings!;
    return (
      settings.fee(shares, price, us: us),
      settings.tax(
        shares,
        price,
        stock: stock!,
        date: date,
        dayTrade: dayTrade,
      ),
    );
  }

  (Exact, Exact)? get _autoCosts => switch ((_shares, _price)) {
    (final shares?, final price?) when data.settings != null && stock != null =>
      _auto(shares, price, date, dayTrade),
    _ => null,
  };

  /// 自動算的手續費與稅，還算不出來時是 null。
  num? get autoFee => _autoCosts?.$1.toNum();
  num? get autoTax => _autoCosts?.$2.toNum();

  num? get feeValue => fee.isEmpty ? autoFee : fee.valueOrZero;
  num? get taxValue => !sell
      ? 0
      : tax.isEmpty
      ? autoTax
      : tax.valueOrZero;

  Exact? get _amount => switch ((_shares, _price)) {
    (final shares?, final price?) => shares * price,
    _ => null,
  };
  num? get amount => _amount?.toNum();

  Exact? get _costs => switch ((feeValue, taxValue)) {
    (final fee?, final tax?) => Exact.of(fee) + Exact.of(tax),
    _ => null,
  };

  /// 買進要付出去、賣出拿回來的錢。
  num? get total => switch ((_amount, _costs)) {
    (final amount?, final costs?) =>
      (sell ? amount - costs : amount + costs).toNum(),
    _ => null,
  };

  /// 那天最多能賣幾股，還不知道時是 null。
  num? get sellable => _book?.sellableAt(date).toNum();

  /// 之後還有賣出，所以能賣的比那天的持股少。
  bool get limitedLater =>
      _book != null && _book!.sellableAt(date) < _book!.sharesAt(date);

  /// 記完之後，那天有幾股。
  num? get after => switch ((_book, _shares)) {
    (final book?, final shares?) => () {
      final held = book.sharesAt(date);
      return (sell ? held - shares : held + shares).toNum();
    }(),
    _ => null,
  };

  /// 賣掉大約賺賠多少，以及報酬率。
  ({num profit, num? rate})? get outcome {
    if (!sell) return null;
    final (shares, price, costs) = (_shares, _price, _costs);
    if (shares == null || price == null || costs == null) return null;
    final sale = _book?.sale(date, shares, price, costs, editing: editing);
    if (sale == null) return null;
    return (
      profit: sale.profit.toNum(),
      rate: sale.cost.isPositive
          ? sale.profit.toNum() / sale.cost.toNum() * 100
          : null,
    );
  }

  bool get tooMany => switch ((sell, _shares, sellable)) {
    (true, final shares?, final most?) => shares > Exact.of(most),
    _ => false,
  };

  /// 同一天有買進的台股才可能是當沖。
  bool get canDayTrade =>
      dayTrade ||
      sell &&
          stock != null &&
          FeeSettings.canDayTrade(stock!, date) &&
          (data.recordsOf(_stockId)?.trades ?? const <StockTrade>[]).any(
            (t) => !t.sell && t.date == date && !t.fromDividend,
          );

  // ── 存檔 ───────────────────────────────────────────────────

  /// 照畫面由上到下檢查，回傳第一個問題，並切到那一格。
  TradeProblem? check() {
    problem = stock == null && editing == null
        ? TradeProblem.stock
        : _shares == null
        ? TradeProblem.shares
        : _price == null
        ? TradeProblem.price
        : fee.broken
        ? TradeProblem.fee
        : sell && tax.broken
        ? TradeProblem.tax
        : !data.ready(_stockId)
        ? TradeProblem.records
        : tooMany
        ? TradeProblem.tooMany
        : null;
    final input = switch (problem) {
      TradeProblem.shares || TradeProblem.tooMany => shares,
      TradeProblem.price => price,
      TradeProblem.fee => fee,
      TradeProblem.tax => tax,
      _ => null,
    };
    if (input != null) {
      _active = input;
      final found = problem;
      input.fail();
      problem = found;
    }
    notifyListeners();
    return problem;
  }

  /// 要送出的內容。沒有自己填的手續費與稅不送，由伺服器計算。
  Json body() => {
    'stockId': _stockId,
    'type': sell ? 'sell' : 'buy',
    'date': date,
    'shares': _shares!.toNum(),
    'price': _price!.toNum(),
    if (!fee.isEmpty) 'fee': fee.valueOrZero,
    if (sell && !tax.isEmpty) 'tax': tax.valueOrZero,
    'accountId': accountId,
    'note': note.trim(),
    'dayTrade': sell && dayTrade,
  };

  /// 清單裡的這一筆是不是就是 [body]。
  static bool same(StockTrade t, Json body) =>
      t.stockId == body['stockId'] &&
      t.sell == (body['type'] == 'sell') &&
      t.date == body['date'] &&
      sameNumber(t.shares, body['shares'] as num) &&
      sameNumber(t.price, body['price'] as num) &&
      (body['fee'] == null || sameNumber(t.fee, body['fee'] as num)) &&
      (body['tax'] == null || sameNumber(t.tax, body['tax'] as num)) &&
      t.accountId == body['accountId'] &&
      t.note.trim() == body['note'] &&
      t.dayTrade == body['dayTrade'];

  /// 找剛才送出的那一筆。打開表單時就有的不算。
  Future<String?> find(Json body, Set<String> known) async {
    final rows = await data.freshTrades(body['stockId'] as String);
    return rows
        .where((t) => !known.contains(t.id) && same(t, body))
        .firstOrNull
        ?.id;
  }

  Set<String> get known => {
    for (final t in data.recordsOf(_stockId)?.trades ?? const <StockTrade>[])
      t.id,
  };

  late String _original;

  /// 使用者改過內容，關掉前要問。
  bool get dirty => _content != _original;

  String get _content => [
    _stockId,
    _sell,
    _picked == null ? '' : date,
    shares.amount.encode(),
    price.amount.encode(),
    fee.amount.encode(),
    tax.amount.encode(),
    if (_accountPicked) accountId,
    note,
    dayTrade,
  ].join('\n');
}
