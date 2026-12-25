// 投資區測試的假資料，欄位和伺服器相同。
typedef Json = Map<String, dynamic>;

const usdRate = 31.42;

/// 一檔股票，照伺服器的算法補齊其他欄位。[profit] 是台幣的帳面損益。
Json stock(
  String symbol,
  String name,
  num shares,
  num? price, {
  num profit = 0,
  num? dayPercent = 0,
  String market = 'TW',
  String type = 'stock',
  num? fx,
  num realized = 0,
  num dividend = 0,
  bool delisted = false,
  String? quoteDate = '2026-12-24',
}) {
  final rate = fx ?? (market == 'US' ? usdRate : 1);
  final value = shares * (price ?? 0);
  final tw = market == 'TW' && value > 0;
  final fee = tw ? (value * .001425).floor().clamp(1, 1 << 40) : 0;
  final tax = tw
      ? (value * (type == 'etf' ? .001 : .003)).floor().clamp(1, 1 << 40)
      : 0;
  final own = profit / rate;
  final cost = value - fee - tax - own;
  final previous = price == null || dayPercent == null
      ? null
      : price / (1 + dayPercent / 100);
  return {
    'id': symbol,
    'symbol': symbol,
    'name': name,
    'market': market,
    'stockType': type,
    'currency': market == 'US' ? 'USD' : 'TWD',
    'fxRateToTwd': rate,
    'totalShares': shares,
    'avgCost': shares > 0 ? cost / shares : 0,
    'totalCost': cost,
    'totalCostTwd': (cost * rate).round(),
    'currentPrice': price ?? 0,
    'marketValue': value,
    'marketValueTwd': (value * rate).round(),
    'estSellFee': fee,
    'estSellTax': tax,
    'estimatedNet': value - fee - tax,
    'estimatedProfit': own,
    'estimatedProfitTwd': profit,
    'returnRate': cost > 0 ? own / cost * 100 : 0,
    'totalDividend': dividend / rate,
    'totalDividendTwd': dividend,
    'realizedPL': realized / rate,
    'realizedPLTwd': realized,
    'previousClose': previous,
    'dayChange': previous == null ? null : price! - previous,
    'dayChangePercent': dayPercent,
    'dayGainTwd': previous == null || shares == 0
        ? null
        : ((price! - previous) * shares * rate).round(),
    'quoteDate': price == null ? null : quoteDate,
    'delisted': delisted,
  };
}

Json trade(
  String id,
  String stockId,
  String type,
  String date,
  num shares,
  num price, {
  num fee = 0,
  num tax = 0,
  String account = 'broker',
  String note = '',
  String dividendId = '',
  num at = 0,
}) => {
  'id': id,
  'stock_id': stockId,
  'symbol': stockId,
  'type': type,
  'date': date,
  'shares': shares,
  'price': price,
  'fee': fee,
  'tax': tax,
  'account_id': account,
  'note': note,
  'day_trade': 0,
  'linked_dividend_id': dividendId,
  'created_at': at,
};

Json dividend(
  String id,
  String stockId,
  String date,
  num cash, {
  num shares = 0,
  String account = 'bank',
}) => {
  'id': id,
  'stock_id': stockId,
  'symbol': stockId,
  'date': date,
  'cash_dividend': cash,
  'stock_dividend_shares': shares,
  'account_id': account,
  'note': '',
  'reinvest': 0,
  'reinvest_shares': 0,
  'reinvest_price': 0,
};

List<Json> demoStocks() => [
  stock(
    'VOO',
    'Vanguard 標普500',
    18,
    628.90,
    profit: 27153,
    dayPercent: .62,
    market: 'US',
    type: 'etf',
    dividend: 730,
    quoteDate: '2026-12-23',
  ),
  stock(
    'AAPL',
    'Apple',
    24,
    271.30,
    profit: 24636,
    dayPercent: -.35,
    market: 'US',
    dividend: 420,
    quoteDate: '2026-12-23',
  ),
  stock(
    '0050',
    '元大台灣50',
    2700,
    68.40,
    profit: 23418,
    dayPercent: .59,
    type: 'etf',
    dividend: 2700,
  ),
  stock(
    '2884',
    '玉山金',
    4000,
    34.20,
    profit: 19546,
    dayPercent: .29,
    dividend: 4800,
  ),
  stock(
    '2330',
    '台積電',
    80,
    1465,
    profit: 27649,
    dayPercent: 1.03,
    dividend: 1075,
  ),
  stock(
    '00919',
    '群益台灣精選高息',
    4500,
    22.85,
    profit: -4068,
    dayPercent: -.44,
    type: 'etf',
    dividend: 8100,
  ),
  stock(
    '2603',
    '長榮',
    400,
    188.50,
    profit: -6889,
    dayPercent: -1.05,
    dividend: 1100,
  ),
  stock('2317', '鴻海', 0, 214.5, realized: 5952),
];

List<Json> demoTrades() => [
  trade('t9', '2330', 'buy', '2026-08-19', 30, 1155, fee: 56, at: 9),
  trade('t8', '2317', 'sell', '2026-06-11', 200, 168, fee: 47, tax: 100, at: 8),
  trade('t7', '2603', 'buy', '2026-05-06', 400, 203.9, fee: 116, at: 7),
  trade('t6', '2330', 'buy', '2026-03-10', 50, 1085, fee: 77, at: 6),
  trade('t5', '00919', 'buy', '2026-02-24', 4500, 23.6, fee: 151, at: 5),
  trade('t4', 'VOO', 'buy', '2026-01-15', 18, 580.89, at: 4),
  trade('t3', '2884', 'buy', '2025-11-04', 4000, 29.1, fee: 165, at: 3),
  trade('t2', '0050', 'buy', '2025-05-20', 2700, 59.5, fee: 228, at: 2),
  trade('t1', '2317', 'buy', '2025-04-02', 200, 137.4, fee: 39, at: 1),
];

List<Json> demoDividends() => [
  dividend('d8', '00919', '2026-12-31', 2430),
  dividend('d7', '00919', '2026-09-28', 2430),
  dividend('d6', '2884', '2026-08-13', 4800),
  dividend('d5', '2603', '2026-07-23', 1100),
  dividend('d4', '2330', '2026-07-09', 1075),
  dividend('d3', '0050', '2026-07-31', 2700),
  dividend('d2', '00919', '2026-06-26', 5670),
  dividend('d1', '0050', '2025-12-30', 1080),
];

List<Json> demoSales() => [
  {
    'id': 's1',
    'stockId': '2317',
    'symbol': '2317',
    'name': '鴻海',
    'currency': 'TWD',
    'date': '2026-06-11',
    'shares': 200,
    'sellPrice': 168,
    'sellRevenue': 33453,
    'totalCost': 27501,
    'realizedPL': 5952,
    'realizedPLTwd': 5952,
    'returnRate': 21.64,
  },
];

Json plan(
  String id,
  String stockId,
  String name,
  num amount,
  String start, {
  String last = '',
  bool active = true,
  String reason = '',
  String since = '',
  String frequency = 'monthly',
  String currency = 'TWD',
}) => {
  'id': id,
  'stockId': stockId,
  'symbol': stockId,
  'stockName': name,
  'currency': currency,
  'amount': amount,
  'frequency': frequency,
  'startDate': start,
  'lastGenerated': last,
  'accountId': 'broker',
  'note': '',
  'isActive': active,
  'stopReason': reason,
  'stopSince': since,
};

List<Json> demoPlans() => [
  plan('p1', '0050', '元大台灣50', 5000, '2025-06-06', last: '2026-12-06'),
  plan(
    'p2',
    'VOO',
    'Vanguard 標普500',
    300,
    '2026-01-15',
    last: '2026-12-15',
    currency: 'USD',
  ),
  plan(
    'p3',
    '2884',
    '玉山金',
    3000,
    '2026-03-20',
    last: '2026-12-20',
    reason: 'amount',
    since: '2026-12-20',
  ),
  plan('p4', '00919', '群益台灣精選高息', 3000, '2026-02-16', active: false),
];
