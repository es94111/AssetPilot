// 投資區的計算。golden.json 的答案由伺服器的 Go 程式產生，兩邊要一致。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/screens/stocks/dividend_year.dart';
import 'package:assetpilot/screens/stocks/exact.dart';
import 'package:assetpilot/screens/stocks/holdings_view.dart';
import 'package:assetpilot/screens/stocks/invest_models.dart';
import 'package:assetpilot/screens/stocks/invest_text.dart';
import 'package:assetpilot/screens/stocks/plan_text.dart';
import 'package:assetpilot/screens/stocks/plans_tab.dart';
import 'package:assetpilot/screens/stocks/recurring_plan.dart';
import 'package:assetpilot/screens/stocks/trade_math.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_fixture.dart' as fake;

final today = DateTime(2026, 12, 24);

Portfolio portfolio(List<fake.Json> stocks, [fake.Json summary = const {}]) =>
    Portfolio.fromJson(
      (fake.InvestServer(stocks: stocks)..summary = summary).portfolio,
    );

StockTrade trade(
  String type,
  String date,
  num shares,
  num price, {
  num fee = 0,
  num tax = 0,
  num at = 0,
  String note = '',
  String dividendId = '',
}) => StockTrade.fromJson(
  fake.trade(
    '$type$date$at',
    's',
    type,
    date,
    shares,
    price,
    fee: fee,
    tax: tax,
    at: at,
    note: note,
    dividendId: dividendId,
  ),
);

void main() {
  final golden = jsonDecode(
    File(
      Platform.environment['INVEST_GOLDEN'] ?? 'test/stocks/golden.json',
    ).readAsStringSync(),
  ) as Json;
  List<Json> cases(String name) => (golden[name] as List).cast<Json>();

  test('手續費與交易稅和伺服器相同', () {
    for (final c in cases('fees')) {
      final settings = FeeSettings.fromJson({
        'feeRate': c['feeRate'],
        'feeDiscount': c['feeDiscount'],
        'feeMinLot': c['feeMinLot'],
        'feeMinOdd': c['feeMinOdd'],
        'sellTaxRateStock': c['stock'],
        'sellTaxRateEtf': c['etf'],
        'sellTaxRateWarrant': c['warrant'],
        'sellTaxMin': c['taxMin'],
      });
      final stock = Holding.fromJson({
        'symbol': c['symbol'],
        'market': c['market'],
        'stockType': c['type'],
      });
      final shares = Exact.tryParse(c['shares'] as String)!;
      final price = Exact.tryParse(c['price'] as String)!;
      expect(
        [
          settings.fee(shares, price, us: stock.us).toNum(),
          settings
              .tax(
                shares,
                price,
                stock: stock,
                date: c['date'] as String,
                dayTrade: c['dayTrade'] as bool,
              )
              .toNum(),
        ],
        [c['fee'], c['tax']],
        reason: '$c',
      );
    }
  });

  test('賣出大約賺賠和伺服器的先進先出相同', () {
    for (final c in cases('sales')) {
      final rows = (c['trades'] as List).cast<Json>();
      final trades = [
        for (final (i, row) in rows.indexed)
          StockTrade.fromJson({...row, 'id': 't$i', 'created_at': i}),
      ];
      final last = trades.last;
      final book = TradeBook(trades.take(trades.length - 1), const []);
      final sale = book.sale(
        last.date,
        Exact.of(last.shares),
        Exact.of(last.price),
        Exact.of(last.fee) + Exact.of(last.tax),
      )!;
      expect(sale.profit.toNum(), closeTo(c['profit'] as num, 1e-6), reason: '$c');
      expect(sale.cost.toNum(), closeTo(c['cost'] as num, 1e-6), reason: '$c');
      expect(
        book.sellableAt(last.date) >= Exact.of(last.shares),
        isTrue,
        reason: '$c',
      );
    }
  });

  test('下一次扣款日和伺服器相同', () {
    for (final row in (golden['next'] as List).cast<List<dynamic>>()) {
      final [last, frequency, start, next] = row.cast<String>();
      expect(
        ymd(
          nextPlanDate(
            lastGenerated: last,
            startDate: start,
            frequency: PlanFrequency.values.byName(frequency),
          )!,
        ),
        next,
        reason: '$row',
      );
    }
  });

  test('還沒扣過的定期定額，下次就是開始日；漏掉的期數會說出來', () {
    expect(
      nextPlanDate(
        lastGenerated: '',
        startDate: '2027-01-05',
        frequency: PlanFrequency.monthly,
      ),
      DateTime(2027, 1, 5),
    );
    int missed(String start) => missedPeriods(
      lastGenerated: '',
      startDate: start,
      frequency: PlanFrequency.monthly,
      today: today,
    );
    expect(missed('2026-10-05'), 3);
    expect(missed('2026-12-24'), 0);
  });

  test('接下來 30 天的扣款不同幣別分開，暫停的不算', () {
    final plans = [
      for (final row in fake.demoPlans()) RecurringPlan.fromJson(row),
    ];
    expect(upcomingCost(plans, today), {'TWD': 8000, 'USD': 300});
  });

  group('小數', () {
    test('剛好整數的邊界不會少 1 元', () {
      final amount = Exact.of(14035.087719298246);
      expect((Exact.of(1000) * Exact.of(1.1)).toNum(), 1100);
      expect((Exact.of(0.1) + Exact.of(0.2)).toString(), '0.3');
      expect(amount.floor.toNum(), 14035);
      expect(Exact.of(1e-7).toString(), '0.0000001');
      expect(Exact.of(1.5e21) > Exact.of(1e21), isTrue);
      expect(Exact.tryParse('abc'), isNull);
    });
  });

  group('能賣幾股', () {
    test('補記以前的賣出時，之後也不能變成負的', () {
      final book = TradeBook([
        trade('buy', '2026-01-05', 1000, 10),
        trade('sell', '2026-03-05', 800, 12),
      ], const []);
      expect(book.sellableAt('2026-02-01').toNum(), 200);
      expect(book.sellableAt('2026-01-01').toNum(), 0);
      expect(book.sellableAt('2026-04-01').toNum(), 200);
    });

    test('沒有對應買進的配股也算，有對應的不重複算', () {
      final gift = StockDividend.fromJson(
        fake.dividend('g', 's', '2026-02-01', 0, shares: 50),
      );
      final buy = trade('buy', '2026-01-05', 1000, 10);
      expect(TradeBook([buy], [gift]).sharesAt('2026-02-01').toNum(), 1050);
      final linked = trade(
        'buy',
        '2026-02-01',
        50,
        0,
        dividendId: 'g',
        note: '[SYNTH] 股票股利',
      );
      expect(
        TradeBook([buy, linked], [gift]).sharesAt('2026-02-01').toNum(),
        1050,
      );
    });

    test('正在編輯的那一筆不算', () {
      final sell = trade('sell', '2026-03-05', 800, 12);
      final buy = trade('buy', '2026-01-05', 1000, 10);
      final book = TradeBook([buy, sell], const [], skip: sell.id);
      expect(book.sellableAt('2026-03-05').toNum(), 1000);
    });
  });

  group('合計', () {
    test('示範帳本和設計稿相同，總報酬就是三項相加', () {
      final p = portfolio(fake.demoStocks());
      expect(p.value, 1177168);
      expect(p.profit, 111445);
      expect(p.realized, 5952);
      expect(p.dividend, 18925);
      expect(p.totalReturn, 136322);
      expect(p.profit! + p.realized! + p.dividend!, p.totalReturn);
    });

    test('沒有股價的不當成 0，而且說出有幾檔沒算進去', () {
      final p = portfolio([
        ...fake.demoStocks(),
        fake.stock('6488', '環球晶', 100, null),
      ]);
      final missing = p.byId['6488']!;
      expect(missing.price, isNull);
      expect(missing.valueTwd, isNull);
      expect(missing.profitTwd, isNull);
      expect(missing.dayGain, isNull);
      expect(p.unpriced, 1);
      expect(p.value, 1177168);
      expect(p.profit, 111445);
    });

    test('美股沒有匯率時不當成台幣', () {
      final p = portfolio([
        fake.stock('0050', '元大台灣50', 100, 68.4, profit: 100),
        fake.stock('VOO', 'Vanguard', 18, 628.9, market: 'US', fx: 1),
      ]);
      expect(p.value, 6840);
      expect(p.unrated, 1);
      expect(p.byId['VOO']!.valueTwd, isNull);
      expect(p.byId['VOO']!.value, closeTo(11320.2, 1e-6));
    });

    test('一檔都算不出來時是不知道，不是 0', () {
      final p = portfolio([fake.stock('6488', '環球晶', 100, null)]);
      expect([p.value, p.profit, p.totalReturn], [null, null, null]);
    });

    test('舊的伺服器沒有新欄位也算得出來，漲跌是不知道', () {
      final stocks = [
        for (final s in fake.demoStocks())
          {...s}..removeWhere(
            (key, _) => {
              'previousClose',
              'dayChange',
              'dayChangePercent',
              'dayGainTwd',
              'quoteDate',
              'realizedPLTwd',
            }.contains(key),
          ),
      ];
      final p = portfolio(stocks, {
        'realizedTwd': null,
        'dayChangeTwd': null,
        'dayChangePercent': null,
        'dayChangeComplete': null,
        'dayDate': null,
      });
      expect([p.dayChange, p.dayPercent, p.dayDate], [null, null, null]);
      expect(p.byId['2330']!.dayGain, isNull);
      expect(p.realized, 5952);
      expect(p.totalReturn, 136322);
    });

    test('外幣有賣過但不知道台幣金額時，總報酬是不知道', () {
      final p = portfolio(
        [
          {
            ...fake.stock('VOO', 'V', 1, 600, market: 'US', realized: 3142),
            'realizedPLTwd': null,
          },
        ],
        {'realizedTwd': null},
      );
      expect(p.realized, isNull);
      expect(p.totalReturn, isNull);
    });

    test('含股利報酬率用買進一共花的錢當分母', () {
      final stock = portfolio(fake.demoStocks()).byId['2330']!;
      final trades = [
        trade('buy', '2026-03-10', 50, 1085, fee: 77),
        trade('buy', '2026-08-19', 30, 1155, fee: 56),
      ];
      expect(stock.totalRate(trades), closeTo(28724 / 89033 * 100, .001));
      expect(stock.totalRate(const []), isNull);
    });
  });

  group('股價是不是舊的', () {
    Portfolio two(String a, String b) => portfolio([
      fake.stock('A', 'A', 1, 10, quoteDate: a),
      fake.stock('B', 'B', 1, 10, quoteDate: b),
    ]);
    test('同一個市場的別檔已經更新', () {
      final p = two('2026-12-22', '2026-12-24');
      expect(p.staleSince(p.byId['A']!, today), DateTime(2026, 12, 22));
      expect(p.staleSince(p.byId['B']!, today), isNull);
    });
    test('全部都一樣舊，連假五天內不算', () {
      var p = two('2026-12-19', '2026-12-19');
      expect(p.staleSince(p.byId['A']!, today), isNull);
      p = two('2026-12-18', '2026-12-18');
      expect(p.staleSince(p.byId['A']!, today), DateTime(2026, 12, 18));
    });
    test('伺服器沒有給交易日時，用最後寫入的時間', () {
      final p = portfolio([
        {
          ...fake.stock('A', 'A', 1, 10, quoteDate: null),
          'updatedAt': DateTime.utc(2026, 12, 1).millisecondsSinceEpoch,
        },
      ]);
      expect(p.staleSince(p.stocks.single, today), DateTime(2026, 12));
    });
    test('美股和台股的交易日不同，不互相比較', () {
      final p = portfolio([
        fake.stock('A', 'A', 1, 10, quoteDate: '2026-12-22', market: 'US'),
        fake.stock('B', 'B', 1, 10),
      ]);
      expect(p.staleSince(p.byId['A']!, today), isNull);
    });
  });

  test('日期的寫法和網頁相同', () {
    String at(int month, int day, [int year = 2026]) =>
        quoteDay(DateTime(year, month, day), today);
    expect(at(12, 24), '今天');
    expect(at(12, 18), '週五');
    expect(at(12, 17), '12/17');
    expect(at(12, 24, 2025), '2025/12/24');
  });

  test('排序：不知道的不管怎麼排都在最後', () {
    final stocks = portfolio([
      fake.stock('A', 'A', 1, 10),
      fake.stock('B', 'B', 1, null),
      fake.stock('C', 'C', 1, 30),
    ]).held;
    String order(HoldingsView view) =>
        view.order(stocks).map((s) => s.symbol).join();
    expect(order(const HoldingsView()), 'CAB');
    expect(order(const HoldingsView(reverse: true)), 'ACB');
    expect(
      order(const HoldingsView(sort: HoldingSort.symbol, reverse: true)),
      'CBA',
    );
  });

  test('同一份股利只算一次，資料換過才重算', () {
    final server = fake.InvestServer();
    final years = DividendYearOnce();
    final p = Portfolio.fromJson(server.portfolio);
    final dividends = jsonRows(server.dividends, StockDividend.fromJson);
    final trades = jsonRows(server.trades, StockTrade.fromJson);
    DividendYear of(int year, List<StockDividend> dividends) => years.of(
      year: year,
      today: today,
      dividends: dividends,
      portfolio: p,
      trades: trades,
    );
    final first = of(2026, dividends);
    expect(of(2026, dividends), same(first));
    expect(of(2025, dividends), isNot(same(first)));
    expect(of(2026, [...dividends]), isNot(same(first)));
  });

  test('股利分成已領、等入帳、預估，已經記過的月份不再估', () {
    final server = fake.InvestServer();
    final p = Portfolio.fromJson(server.portfolio);
    DividendYear of(int year) => DividendYear(
      year: year,
      today: today,
      dividends: jsonRows(server.dividends, StockDividend.fromJson),
      stocks: p.byId,
      trades: jsonRows(server.trades, StockTrade.fromJson),
    );
    final now = of(2026);
    expect(now.received[8], 2430);
    expect(now.totalReceived, 2430 + 4800 + 1100 + 1075 + 2700 + 5670);
    // 12/31 的已經記了，還沒到日子；0050 去年 12 月發過，今年還沒有。
    expect(now.waiting[11], 2430);
    expect(now.estimated[11], 1080);
    expect(now.totalEstimated, 1080);
    final last = of(2025);
    expect(last.totalReceived, 1080);
    expect(last.totalEstimated, 0);
  });
}
