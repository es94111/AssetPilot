import '../../ledger_clock.dart';
import 'exact.dart';

typedef Json = Map<String, dynamic>;

/// 差幾天，不受日光節約時間影響。
int daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;

/// 沒有值或看不懂時是 null，不當成 0。
num? jsonNumber(Object? value) => switch (value) {
  num() => value.isFinite ? value : null,
  String() => num.tryParse(value),
  _ => null,
};

String jsonText(Object? value) => value == null ? '' : '$value';

bool jsonFlag(Object? value) =>
    value == true || value == 1 || value == '1' || value == 'true';

List<T> jsonRows<T>(Object? rows, T Function(Json row) read) => [
  if (rows is List)
    for (final row in rows)
      if (row is Map) read(row.cast<String, dynamic>()),
];

/// 一檔股票。沒有的資料一律是 null，畫面寫「—」。
class Holding {
  Holding.fromJson(Json json)
    : id = jsonText(json['id']),
      symbol = jsonText(json['symbol']),
      _name = jsonText(json['name']),
      market = json['market'] == 'US' ? 'US' : 'TW',
      type = _text(json['stockType'] ?? json['stock_type'], 'stock'),
      currency = _text(
        json['currency'],
        json['market'] == 'US' ? 'USD' : 'TWD',
      ),
      _fx = jsonNumber(json['fxRateToTwd']),
      shares = jsonNumber(json['totalShares']) ?? 0,
      avgCost = jsonNumber(json['avgCost']) ?? 0,
      cost = jsonNumber(json['totalCost']) ?? 0,
      _costTwd = jsonNumber(json['totalCostTwd']),
      _price = jsonNumber(json['currentPrice'] ?? json['current_price']),
      _value = jsonNumber(json['marketValue']),
      _valueTwd = jsonNumber(json['marketValueTwd']),
      _net = jsonNumber(json['estimatedNet']),
      sellFee = jsonNumber(json['estSellFee']) ?? 0,
      sellTax = jsonNumber(json['estSellTax']) ?? 0,
      _profit = jsonNumber(json['estimatedProfit']),
      _profitTwd = jsonNumber(json['estimatedProfitTwd']),
      _returnRate = jsonNumber(json['returnRate']),
      dividend = jsonNumber(json['totalDividend']) ?? 0,
      _dividendTwd = jsonNumber(json['totalDividendTwd']),
      realized = jsonNumber(json['realizedPL']) ?? 0,
      _realizedTwd = jsonNumber(json['realizedPLTwd']),
      _dayChange = jsonNumber(json['dayChange']),
      _dayPercent = jsonNumber(json['dayChangePercent']),
      hasDayGain = json.containsKey('dayGainTwd'),
      _dayGain = jsonNumber(json['dayGainTwd']),
      quoteDate = DateTime.tryParse(jsonText(json['quoteDate'])),
      _updatedAt = jsonNumber(json['updatedAt']) ?? 0,
      dividendMonths = [
        for (final month in json['dividendMonths'] is List
            ? json['dividendMonths'] as List
            : const [])
          if (jsonNumber(month) case final month?) month.toInt(),
      ],
      note = jsonText(json['note']),
      delisted = jsonFlag(json['delisted']);

  static String _text(Object? value, String fallback) {
    final text = jsonText(value);
    return text.isEmpty ? fallback : text;
  }

  final String id, symbol, market, currency;

  /// stock、etf 或 warrant。
  final String type;
  final String _name;
  final num shares, avgCost, cost, sellFee, sellTax, dividend, realized;
  final num? _fx, _price, _value, _valueTwd, _net, _profit, _profitTwd;
  final num? _costTwd, _returnRate, _dividendTwd, _realizedTwd;
  final num? _dayChange, _dayPercent, _dayGain;

  /// 伺服器會不會算當天的賺賠，舊的伺服器不會。
  final bool hasDayGain;
  final num _updatedAt;

  /// 往年在哪幾個月配息。
  final List<int> dividendMonths;
  final String note;

  /// 現價是哪一個交易日的。舊的伺服器不會說，是 null。
  final DateTime? quoteDate;
  final bool delisted;

  String get name => _name.isEmpty ? symbol : _name;
  bool get held => shares > 0;
  bool get us => market == 'US';

  /// 沒有匯率時伺服器用 1 代替，1 美元不會是 1 台幣，所以當成不知道。
  num? get fx => currency == 'TWD'
      ? 1
      : (_fx ?? 0) <= 0 || _fx == 1
      ? null
      : _fx;

  /// 伺服器用 0 表示還沒有股價。
  num? get price => (_price ?? 0) > 0 ? _price : null;
  bool get priced => price != null;

  /// 股價最晚是哪一天的。伺服器沒有給交易日時用最後寫入的時間，股價只會更舊。
  DateTime? get priceDay =>
      quoteDate ??
      (_updatedAt > 0
          ? LedgerDate.dateOnly(
              LedgerClock.at(
                DateTime.fromMillisecondsSinceEpoch(
                  _updatedAt.toInt(),
                  isUtc: true,
                ),
              ),
            )
          : null);

  num? _known(num? value) => priced ? value : null;
  num? _knownTwd(num? value) => fx == null ? null : value;

  num? get value => _known(_value);
  num? get valueTwd => _known(_knownTwd(_valueTwd));

  /// 現在全賣，扣掉手續費和稅大約拿回多少。
  num? get net => _known(_net);
  num? get profit => _known(_profit);
  num? get profitTwd => _known(_knownTwd(_profitTwd));
  num? get costTwd => _knownTwd(_costTwd);

  /// 帳面報酬率。成本是 0（全是配股）時沒有意義。
  num? get returnRate => cost > 0 ? _known(_returnRate) : null;

  num? get dividendTwd => dividend == 0 ? 0 : _knownTwd(_dividendTwd);
  num? get realizedTwd => realized == 0
      ? 0
      : _knownTwd(_realizedTwd ?? (currency == 'TWD' ? realized : null));

  /// 每股漲跌。
  num? get dayChange => _known(_dayChange);
  num? get dayPercent => _known(_dayPercent);

  /// 那一天真正賺賠多少，約當台幣。當天買進的從買價算起，賣出的算到賣價，所以
  /// 只用伺服器算好的，不能自己用每股漲跌乘股數。不知道時是 null。
  num? get dayGain => _known(_knownTwd(_dayGain));

  /// 帳面損益＋已賣出損益＋已領股利，原幣。
  num? get totalReturn => switch (held ? profit : 0) {
    final profit? => _sum([profit, realized, dividend]),
    null => null,
  };

  num? get totalReturnTwd => switch ((
    held ? profitTwd : 0,
    realizedTwd,
    dividendTwd,
  )) {
    (final a?, final b?, final c?) => a.round() + b.round() + c.round(),
    _ => null,
  };

  /// 含股利報酬率：總報酬 ÷ 買進一共花的錢（含手續費，已經賣掉的也算）。
  /// 用原幣算，匯率變動才不會混進去。
  num? totalRate(Iterable<StockTrade> trades) {
    final gain = totalReturn;
    var invested = Exact.zero;
    for (final t in trades) {
      if (!t.sell) invested += t.amount + Exact.of(t.fee);
    }
    if (gain == null || !invested.isPositive) return null;
    return gain / invested.toNum() * 100;
  }

  bool matches(String query) {
    final words = query.trim().toLowerCase();
    return name.toLowerCase().contains(words) ||
        symbol.toLowerCase().contains(words);
  }

  static num _sum(List<num> values) =>
      values.fold(Exact.zero, (sum, v) => sum + Exact.of(v)).toNum();
}

/// 全部持股與合計。合計從每一檔加起來，和清單一定對得上。
class Portfolio {
  Portfolio.fromJson(Json json)
    : stocks = jsonRows(json['stocks'], Holding.fromJson),
      _summary = json['portfolioSummary'] is Map
          ? (json['portfolioSummary'] as Map).cast<String, dynamic>()
          : const {};

  final List<Holding> stocks;
  final Json _summary;

  late final List<Holding> held = [
    for (final s in stocks)
      if (s.held) s,
  ];
  late final List<Holding> sold = [
    for (final s in stocks)
      if (!s.held) s,
  ];

  late final Map<String, Holding> byId = {for (final s in stocks) s.id: s};

  /// 算得出台幣市值的持股。
  late final List<Holding> _valued = [
    for (final s in held)
      if (s.valueTwd != null) s,
  ];

  /// 總市值。有持股但一檔都算不出來時是 null，不是 0。
  late final num? value = held.isNotEmpty && _valued.isEmpty
      ? null
      : _total(_valued.map((s) => s.valueTwd));

  /// 沒有股價、沒有匯率的持股，沒有算進合計。
  late final int unpriced = held.where((s) => !s.priced).length;
  late final int unrated = held.where((s) => s.priced && s.fx == null).length;
  bool get complete => _valued.length == held.length;

  // ── 今天漲跌 ─────────────────────────────────────────────

  /// 還在交易的持股。下市的本來就沒有漲跌，不算少。
  late final List<Holding> _trading = [
    for (final s in held)
      if (!s.delisted) s,
  ];
  late final int _moved = _trading.where((s) => s.dayPercent != null).length;

  /// 有漲跌但沒有匯率的外幣。伺服器用 1 換算，它的合計就混進了外幣。
  late final List<Holding> _mixedDay = [
    for (final s in _trading)
      if (s.dayPercent != null && s.fx == null) s,
  ];

  /// 今天的漲跌。混進來的外幣要扣掉；不知道是多少、或扣掉就沒有剩下的，就是
  /// 不知道。
  late final num? dayChange = () {
    final sum = jsonNumber(_summary['dayChangeTwd']);
    if (sum == null || _mixedDay.isEmpty) return sum;
    if (_mixedDay.length >= _moved ||
        _mixedDay.any((s) => s._dayGain == null)) {
      return null;
    }
    return _mixedDay.fold<num>(sum, (rest, s) => rest - s._dayGain!);
  }();
  num? get dayPercent => dayChange == null || _mixedDay.isNotEmpty
      ? null
      : jsonNumber(_summary['dayChangePercent']);

  /// 舊的伺服器不會說，不當成少了。
  bool get dayComplete => switch (_summary['dayChangeComplete']) {
    false => false,
    true => unrated == 0,
    _ => true,
  };

  /// 伺服器還在背景查漲跌，過幾秒再讀就會有。舊的伺服器不會說。
  bool get dayPending => _summary['dayChangePending'] == true;

  /// 不知道今天漲跌、或沒有匯率可以換算的檔數。
  late final int dayUnknown = _trading.length - _moved + _mixedDay.length;
  DateTime? get dayDate => DateTime.tryParse(jsonText(_summary['dayDate']));

  // ── 總報酬 ───────────────────────────────────────────────

  /// 帳面損益。一檔都算不出來時是 null。
  late final num? profit = held.isNotEmpty && _valued.isEmpty
      ? null
      : _total(_valued.map((s) => s.profitTwd));

  /// 有股價的持股一共花了多少。
  late final num cost = _total(_valued.map((s) => s.costTwd));

  /// 帳面報酬率，只算有股價的持股。
  num? get profitRate {
    return profit == null || cost <= 0 ? null : profit! / cost * 100;
  }

  /// 舊的伺服器沒有合計，從每一檔加起來；有一檔不知道就是 null。
  late final num? realized =
      (_mixed((s) => s.realized)
              ? null
              : jsonNumber(_summary['realizedTwd']))
          ?.round() ??
      (stocks.every((s) => s.realizedTwd != null)
          ? stocks
                .fold(Exact.zero, (sum, s) => sum + Exact.of(s.realizedTwd!))
                .toNum()
                .round()
          : null);
  late final num? dividend = _mixed((s) => s.dividend)
      ? null
      : jsonNumber(_summary['totalDividendTwd'])?.round();

  /// 沒有匯率的外幣也在裡面時，伺服器的合計不能用。
  bool _mixed(num Function(Holding) amount) =>
      stocks.any((s) => s.fx == null && amount(s) != 0);

  /// 三項都知道才寫合計，而且就是畫面上那三個數字相加。
  num? get totalReturn => switch ((profit, realized, dividend)) {
    (final a?, final b?, final c?) => a + b + c,
    _ => null,
  };

  /// 占全部股票的百分比。
  double? share(Holding stock) => switch ((stock.valueTwd, value)) {
    (final own?, final all?) when all > 0 => own / all * 100,
    _ => null,
  };

  /// 每個市場最新的交易日。
  late final Map<String, DateTime> _newest = () {
    final newest = <String, DateTime>{};
    for (final s in stocks) {
      final (date, last) = (s.quoteDate, newest[s.market]);
      if (date != null && (last == null || date.isAfter(last))) {
        newest[s.market] = date;
      }
    }
    return newest;
  }();

  /// 股價沒有更新時是停在哪一天。同一個市場的別檔已經有更新的交易日，或超過
  /// 五天（週末加連假）都算。和網頁相同。
  DateTime? staleSince(Holding stock, DateTime today) {
    final date = stock.priceDay;
    if (date == null || !stock.priced || !stock.held) return null;
    final passed =
        stock.quoteDate != null && _newest[stock.market]!.isAfter(date);
    return passed || daysBetween(date, today) > 5 ? date : null;
  }

  static num _total(Iterable<num?> values) =>
      values.nonNulls.fold<num>(0, (sum, v) => sum + v.round());
}

/// 一筆買進或賣出。
class StockTrade {
  StockTrade.fromJson(Json json)
    : id = jsonText(json['id']),
      stockId = jsonText(json['stock_id'] ?? json['stockId']),
      symbol = jsonText(json['symbol']),
      name = jsonText(json['stock_name'] ?? json['stockName']),
      currency = Holding._text(json['currency'], 'TWD'),
      sell = json['type'] == 'sell',
      date = jsonText(json['date']),
      shares = jsonNumber(json['shares']) ?? 0,
      price = jsonNumber(json['price']) ?? 0,
      fee = jsonNumber(json['fee']) ?? 0,
      tax = jsonNumber(json['tax']) ?? 0,
      autoTax = jsonFlag(json['tax_auto_calculated']),
      accountId = jsonText(json['account_id'] ?? json['accountId']),
      note = jsonText(json['note']),
      dayTrade = jsonFlag(json['day_trade'] ?? json['dayTrade']),
      dividendId = jsonText(json['linked_dividend_id']),
      createdAt = jsonNumber(json['created_at'] ?? json['createdAt']) ?? 0;

  final String id, stockId, symbol, name, currency, date, accountId, note;
  final bool sell, autoTax, dayTrade;
  final num shares, price, fee, tax, createdAt;
  final String dividendId;

  DateTime get day => DateTime.tryParse(date) ?? LedgerClock.today();

  /// 可以修改的內容，用來看打開之後有沒有在別的地方改過。
  late final String content = [
    sell,
    date,
    shares,
    price,
    fee,
    tax,
    accountId,
    note,
    dayTrade,
  ].join('\n');

  /// 配股或股利再投資產生的買進，只能從股利紀錄修改。
  bool get fromDividend =>
      !sell &&
      (dividendId.isNotEmpty ||
          price == 0 &&
              RegExp(r'^\s*(\[SYNTH\] )?股票股利').hasMatch(note));

  Exact get amount => Exact.of(shares) * Exact.of(price);

  /// 買進付出去、賣出拿回來的錢，含手續費與稅。
  num get total {
    final costs = Exact.of(fee) + Exact.of(tax);
    return (sell ? amount - costs : amount + costs).toNum();
  }
}

/// 一筆股利。[date] 是發放日，在今天以後的還沒入帳。
class StockDividend {
  StockDividend.fromJson(Json json)
    : id = jsonText(json['id']),
      stockId = jsonText(json['stock_id'] ?? json['stockId']),
      symbol = jsonText(json['symbol']),
      name = jsonText(json['stock_name'] ?? json['stockName']),
      currency = Holding._text(json['currency'], 'TWD'),
      date = jsonText(json['date']),
      cash = jsonNumber(json['cash_dividend'] ?? json['cashDividend']) ?? 0,
      shares =
          jsonNumber(
            json['stock_dividend_shares'] ?? json['stockDividendShares'],
          ) ??
          0,
      accountId = jsonText(json['account_id'] ?? json['accountId']),
      note = jsonText(json['note']),
      reinvest = jsonFlag(json['reinvest']),
      reinvestShares =
          jsonNumber(json['reinvest_shares'] ?? json['reinvestShares']) ?? 0,
      reinvestPrice =
          jsonNumber(json['reinvest_price'] ?? json['reinvestPrice']) ?? 0;

  final String id, stockId, symbol, name, currency, date, accountId, note;
  final num cash, shares, reinvestShares, reinvestPrice;
  final bool reinvest;

  DateTime get day => DateTime.tryParse(date) ?? LedgerClock.today();

  /// 可以修改的內容，用來看打開之後有沒有在別的地方改過。
  late final String content = [
    date,
    cash,
    shares,
    accountId,
    note,
    reinvest,
    reinvestShares,
    reinvestPrice,
  ].join('\n');
}

/// 一筆已經賣出的賺賠。
class StockSale {
  StockSale.fromJson(Json json)
    : id = jsonText(json['id']),
      stockId = jsonText(json['stockId']),
      symbol = jsonText(json['symbol']),
      name = jsonText(json['name'] ?? json['stockName']),
      currency = Holding._text(json['currency'], 'TWD'),
      date = jsonText(json['date']),
      shares = jsonNumber(json['shares']) ?? 0,
      price = jsonNumber(json['sellPrice']) ?? 0,
      revenue = jsonNumber(json['sellRevenue']),
      cost = jsonNumber(json['totalCost']),
      profit = jsonNumber(json['realizedPL']) ?? 0,
      profitTwd = jsonNumber(json['realizedPLTwd']),
      returnRate = jsonNumber(json['returnRate']);

  final String id, stockId, symbol, name, currency, date;
  final num shares, price, profit;
  final num? revenue, cost, profitTwd, returnRate;

  int get year => int.tryParse(date.split('-').first) ?? 0;
  DateTime get day => DateTime.tryParse(date) ?? LedgerClock.today();
}

/// 可以選的帳戶。
class InvestAccount {
  InvestAccount.fromJson(Json json)
    : id = jsonText(json['id']),
      name = jsonText(json['name']),
      currency = Holding._text(json['currency'], 'TWD'),
      _kind = '${json['category'] ?? ''} ${json['account_type'] ?? ''}';

  final String id, name, currency, _kind;

  bool get securities =>
      _kind.contains('securities') || _kind.contains('證券帳戶');
}
