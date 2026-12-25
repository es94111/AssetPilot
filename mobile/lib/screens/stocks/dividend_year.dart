import 'exact.dart';
import 'invest_models.dart';
import 'trade_math.dart';

/// 一年的現金股利，每個月分成三種：已經入帳、等入帳、預估。金額都是台幣。
class DividendYear {
  DividendYear({
    required this.year,
    required DateTime today,
    required List<StockDividend> dividends,
    required Map<String, Holding> stocks,
    required List<StockTrade> trades,
  }) {
    final paidMonths = <(String, int)>{};
    for (final d in dividends) {
      if (d.day.year != year || d.cash <= 0) continue;
      paidMonths.add((d.stockId, d.day.month));
      final rate = d.currency == 'TWD' ? 1 : stocks[d.stockId]?.fx;
      if (rate == null) {
        missingRates.add(d.currency);
        continue;
      }
      final twd = (Exact.of(d.cash) * Exact.of(rate)).toNum().round();
      (d.day.isAfter(today) ? waiting : received)[d.day.month - 1] += twd;
    }
    if (year != today.year) return;
    // 還沒發的月份：現在還持有的股票，照去年同一個月每股發的金額估。
    final books = <String, TradeBook>{};
    for (final d in dividends) {
      final stock = stocks[d.stockId];
      final rate = stock?.fx;
      if (d.day.year != year - 1 ||
          d.day.month < today.month ||
          d.cash <= 0 ||
          stock == null ||
          !stock.held ||
          stock.delisted ||
          rate == null ||
          paidMonths.contains((d.stockId, d.day.month))) {
        continue;
      }
      final book = books[d.stockId] ??= TradeBook(
        trades.where((t) => t.stockId == d.stockId),
        dividends.where((g) => g.stockId == d.stockId),
      );
      final then = book.sharesAt(d.date);
      if (!then.isPositive) continue;
      final cash = Exact.of(d.cash) * Exact.of(stock.shares) / then;
      estimated[d.day.month - 1] += (cash * Exact.of(rate)).toNum().round();
    }
  }

  final int year;
  final received = List<int>.filled(12, 0);
  final waiting = List<int>.filled(12, 0);
  final estimated = List<int>.filled(12, 0);

  /// 沒有匯率、沒有算進去的幣別。
  final missingRates = <String>{};

  static int _sum(List<int> values) => values.fold(0, (sum, v) => sum + v);

  int get totalReceived => _sum(received);
  int get totalWaiting => _sum(waiting);
  int get totalEstimated => _sum(estimated);
  bool get isEmpty =>
      totalReceived == 0 && totalWaiting == 0 && totalEstimated == 0;
}

/// 預估要重算每一檔當時的股數，很慢。資料換過才重算，畫面更新時用上次的。
class DividendYearOnce {
  DividendYear? _last;
  Object? _from;

  DividendYear of({
    required int year,
    required DateTime today,
    required List<StockDividend> dividends,
    required Portfolio portfolio,
    required List<StockTrade> trades,
  }) {
    // 這幾份都沒有自訂比較，所以重新讀取過就算不同。
    final from = (year, today, dividends, portfolio, trades);
    if (_from != from) {
      _from = from;
      _last = DividendYear(
        year: year,
        today: today,
        dividends: dividends,
        stocks: portfolio.byId,
        trades: trades,
      );
    }
    return _last!;
  }
}
