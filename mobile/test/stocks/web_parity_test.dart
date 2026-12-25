// 和網頁用同一組數字：網頁的 tests/lib/investPortfolio.test.ts。改了一邊，另一邊也要改。
import 'package:assetpilot/screens/stocks/exact.dart';
import 'package:assetpilot/screens/stocks/holdings_view.dart';
import 'package:assetpilot/screens/stocks/invest_models.dart';
import 'package:assetpilot/screens/stocks/trade_math.dart';
import 'package:flutter_test/flutter_test.dart';

Holding _holding(String symbol, [Json patch = const {}]) =>
    Holding.fromJson(_row(symbol, patch));

Json _row(String symbol, [Json patch = const {}]) => {
  'id': symbol,
  'symbol': symbol,
  'name': symbol,
  'market': 'TW',
  'currency': 'TWD',
  'stockType': 'stock',
  'delisted': false,
  'totalShares': 10,
  'currentPrice': 12,
  'avgCost': 10,
  'totalCost': 100,
  'totalCostTwd': 100,
  'marketValue': 120,
  'marketValueTwd': 120,
  'estSellFee': 1,
  'estSellTax': 1,
  'estimatedNet': 118,
  'estimatedProfit': 18,
  'estimatedProfitTwd': 18,
  'returnRate': 18,
  'realizedPL': 0,
  'totalDividend': 0,
  'totalDividendTwd': 0,
  'fxRateToTwd': 1,
  ...patch,
};

Portfolio _portfolio(List<Json> stocks, [Json summary = const {}]) =>
    Portfolio.fromJson({
      'stocks': stocks,
      'portfolioSummary': {'totalDividendTwd': 7, ...summary},
    });

StockTrade _trade(
  int id,
  String type,
  String date,
  num shares,
  num price, [
  Json patch = const {},
]) => StockTrade.fromJson({
  'id': 't$id',
  'stock_id': 's',
  'type': type,
  'date': date,
  'shares': shares,
  'price': price,
  'fee': 0,
  'tax': 0,
  'created_at': id,
  ...patch,
});

void main() {
  test('總報酬等於帳面加已賣出加已領股利；沒有股價或匯率的不算進去', () {
    final stocks = [
      _row('A', {'realizedPL': 5}),
      _row('B', {
        'currentPrice': 0,
        'estimatedProfit': -100,
        'estimatedProfitTwd': -100,
        'marketValueTwd': 0,
      }),
      _row('C', {'market': 'US', 'currency': 'USD', 'fxRateToTwd': 1}),
      _row('D', {'totalShares': 0, 'realizedPL': 30}),
    ];
    final all = _portfolio(stocks);
    expect(
      [all.value, all.cost, all.profit, all.profitRate, all.realized],
      [120, 100, 18, 18, 35],
    );
    expect(
      [all.dividend, all.totalReturn, all.held.length],
      [7, 60, 3],
    );
    expect([all.unpriced, all.unrated, all.dayUnknown], [1, 1, 3]);
    expect(all.stocks[1].profitTwd, isNull);
    expect(all.stocks[1].returnRate, isNull);
    // 伺服器有給台幣的已賣出損益時用伺服器的。
    expect(_portfolio(stocks, {'realizedTwd': 40}).totalReturn, 65);
  });

  test('外幣賣過但不知道台幣損益時，總報酬是不知道', () {
    Json us([Json patch = const {}]) => _row('U', {
      'currency': 'USD',
      'market': 'US',
      'fxRateToTwd': 32,
      'realizedPL': 10,
      ...patch,
    });
    expect(Holding.fromJson(us()).realizedTwd, isNull);
    expect(Holding.fromJson(us()).totalReturnTwd, isNull);
    expect(_portfolio([us()]).totalReturn, isNull);
    expect(Holding.fromJson(us({'realizedPLTwd': 320})).realizedTwd, 320);
    expect(Holding.fromJson(us({'realizedPL': 0})).realizedTwd, 0);
  });

  test('外幣沒有匯率時，伺服器用 1 換算的漲跌、已賣出和股利都不能算進台幣', () {
    final tw = _row('A', {'dayChange': 1, 'dayChangePercent': 9});
    final us = _row('B', {
      'market': 'US',
      'currency': 'USD',
      'dayChange': 2,
      'dayChangePercent': 5,
      'dayGainTwd': 20,
      'realizedPL': 10,
      'realizedPLTwd': 10,
      'totalDividend': 3,
      'totalDividendTwd': 3,
    });
    Portfolio reply(List<Json> stocks) => _portfolio(stocks, {
      'realizedTwd': 10,
      'dayChangeTwd': 30,
      'dayChangePercent': 7,
      'dayChangeComplete': true,
    });
    final all = reply([tw, us]);
    expect([all.dayChange, all.dayPercent, all.dayUnknown], [10, null, 1]);
    expect(all.dayComplete, isFalse);
    expect([all.realized, all.dividend, all.totalReturn], [null, null, null]);
    expect(all.stocks[1].realizedTwd, isNull);
    expect(all.stocks[1].totalReturnTwd, isNull);
    expect(reply([us]).dayChange, isNull);
    // 不知道混進多少時不猜，不拿每股漲跌乘股數。
    expect(
      reply([
        tw,
        {...us, 'dayGainTwd': null},
      ]).dayChange,
      isNull,
    );
    final rated = reply([
      tw,
      {...us, 'fxRateToTwd': 32},
    ]);
    expect(
      [rated.dayChange, rated.dayPercent, rated.dayUnknown, rated.realized],
      [30, 7, 0, 10],
    );
    expect(rated.dayComplete, isTrue);
  });

  test('今天賺賠用伺服器算好的，不知道就是不知道；下市的不算少一檔', () {
    Json bought([Json patch = const {}]) => _row('A', {
      'dayChange': 5,
      'dayChangePercent': 50,
      'dayGainTwd': 20,
      ...patch,
    });
    num? gain([Json patch = const {}]) =>
        Holding.fromJson(bought(patch)).dayGain;
    expect(gain(), 20);
    expect(gain({'dayGainTwd': null}), isNull);
    expect(gain({'currentPrice': 0}), isNull);
    expect(gain({'currency': 'USD', 'fxRateToTwd': 1}), isNull);
    final all = _portfolio([
      bought(),
      _row('B', {'delisted': true}),
    ], {'dayChangeTwd': 20});
    expect(all.dayUnknown, 0);
  });

  test('含股利報酬率和占比', () {
    Holding stock([Json patch = const {}]) => _holding('A', {
      'estimatedProfit': 18,
      'realizedPL': 5,
      'totalDividend': 7,
      ...patch,
    });
    final paid = [_trade(1, 'buy', '2026-01-10', 20, 10)];
    expect(stock().totalRate(paid), 15);
    expect(stock().totalRate(const []), isNull);
    expect(stock({'currentPrice': 0}).totalRate(paid), isNull);
    expect(
      stock({'totalShares': 0, 'currentPrice': 0}).totalRate(paid),
      6,
    );
    final all = _portfolio([
      _row('A'),
      _row('B', {'marketValueTwd': 360}),
    ]);
    expect(all.share(all.stocks.first), 25);
  });

  test('全部沒有股價時市值是不知道；一檔都沒有持股時是 0', () {
    final none = _portfolio([
      _row('A', {'currentPrice': 0}),
    ]);
    expect([none.value, none.profit, none.totalReturn], [null, null, null]);
    final sold = _portfolio([
      _row('A', {'totalShares': 0, 'realizedPL': 3}),
    ]);
    expect([sold.value, sold.profit, sold.totalReturn], [0, 0, 10]);
  });

  test('排序：不知道的永遠在最後，再按一次反過來', () {
    final stocks = [
      _holding('A', {'marketValueTwd': 1}),
      _holding('B', {'currentPrice': 0}),
      _holding('C', {'marketValueTwd': 9}),
    ];
    String order(HoldingsView view) =>
        view.order(stocks).map((s) => s.symbol).join();
    expect(order(const HoldingsView()), 'CAB');
    expect(order(const HoldingsView(reverse: true)), 'ACB');
  });

  test('手續費與稅', () {
    final settings = FeeSettings.fromJson({
      'feeRate': .001425,
      'feeDiscount': 1,
      'feeMinLot': 20,
      'feeMinOdd': 1,
      'sellTaxRateStock': .003,
      'sellTaxRateEtf': .001,
      'sellTaxRateWarrant': .001,
      'sellTaxMin': 1,
    });
    num fee(num shares, num price, {bool us = false}) =>
        settings.fee(Exact.of(shares), Exact.of(price), us: us).toNum();
    num tax(num shares, num price, Holding stock, {bool dayTrade = false}) =>
        settings
            .tax(
              Exact.of(shares),
              Exact.of(price),
              stock: stock,
              date: '2026-12-24',
              dayTrade: dayTrade,
            )
            .toNum();
    final tsmc = _holding('2330');
    expect([fee(1, 10), fee(1000, 10), fee(80, 1465)], [1, 20, 167]);
    expect(tax(80, 1465, tsmc), 351);
    expect(tax(1000, 100, tsmc, dayTrade: true), 150);
    expect(tax(1000, 100, _holding('0050', {'stockType': 'etf'})), 100);
    expect(tax(1000, 100, _holding('00679B', {'stockType': 'etf'})), 0);
    expect(fee(1.5, 200, us: true), 0);
  });

  test('能賣幾股：看那一天，也不能讓後來的賣出變成賣超過', () {
    final trades = [
      _trade(1, 'buy', '2026-01-10', 100, 10),
      _trade(2, 'sell', '2026-03-10', 60, 12),
      _trade(3, 'buy', '2026-05-10', 50, 11),
    ];
    final book = TradeBook(trades, const []);
    (num, num) at(TradeBook book, String date) =>
        (book.sellableAt(date).toNum(), book.sharesAt(date).toNum());
    expect(at(book, '2026-01-09'), (0, 0));
    expect(at(book, '2026-02-01'), (40, 100));
    expect(at(book, '2026-06-01'), (90, 90));
    final editing = TradeBook(trades, const [], skip: 't2');
    expect(editing.sellableAt('2026-03-10').toNum(), 100);
    final gift = StockDividend.fromJson({
      'id': 'd1',
      'stock_id': 's',
      'date': '2026-07-01',
      'cash_dividend': 0,
      'stock_dividend_shares': 10,
    });
    expect(TradeBook(trades, [gift]).sellableAt('2026-08-01').toNum(), 100);
    final linked = _trade(4, 'buy', '2026-07-01', 10, 0, {
      'linked_dividend_id': 'd1',
    });
    expect(
      TradeBook([...trades, linked], [gift]).sellableAt('2026-08-01').toNum(),
      100,
    );
  });

  test('賣出的賺賠：先買的先賣，手續費照比例分', () {
    final trades = [
      _trade(1, 'buy', '2026-01-10', 100, 10, {'fee': 20}),
      _trade(2, 'buy', '2026-02-10', 100, 20, {'fee': 20}),
    ];
    final sale = TradeBook(trades, const []).sale(
      '2026-03-01',
      Exact.of(150),
      Exact.of(30),
      Exact.of(19),
    )!;
    expect([sale.cost.toNum(), sale.profit.toNum()], [2030, 4500 - 19 - 2030]);
    // 買進一共花了 3,040，含手續費。
    final rate = _holding('A', {'totalDividend': 0}).totalRate(trades);
    expect(rate, closeTo(18 / 3040 * 100, 1e-9));
  });

  test('紀錄上每一筆賣出的賺賠；修改同一天的第一筆時留在原本的順序', () {
    final trades = [
      _trade(1, 'buy', '2026-01-10', 10, 10),
      _trade(2, 'buy', '2026-02-10', 10, 20),
      _trade(3, 'sell', '2026-03-01', 10, 30),
      _trade(4, 'sell', '2026-03-01', 10, 30),
    ];
    expect(TradeBook(trades, const []).profits, {'t3': 200, 't4': 100});
    final book = TradeBook(trades, const [], skip: 't3');
    num again(StockTrade? editing) => book
        .sale(
          '2026-03-01',
          Exact.of(10),
          Exact.of(30),
          Exact.zero,
          editing: editing,
        )!
        .profit
        .toNum();
    expect(again(trades[2]), 200);
    expect(again(null), 100);
  });
}
