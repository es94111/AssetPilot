import 'exact.dart';
import 'invest_models.dart';

/// 使用者的手續費與稅率。算法和伺服器 `internal/stocks/fees.go` 相同，要一起改。
class FeeSettings {
  FeeSettings.fromJson(Json json)
    : feeRate = _read(json, 'feeRate', '0.001425'),
      feeDiscount = _read(json, 'feeDiscount', '1'),
      feeMinLot = _read(json, 'feeMinLot', '20'),
      feeMinOdd = _read(json, 'feeMinOdd', '1'),
      taxStock = _read(json, 'sellTaxRateStock', '0.003'),
      taxEtf = _read(json, 'sellTaxRateEtf', '0.001'),
      taxWarrant = _read(json, 'sellTaxRateWarrant', '0.001'),
      taxMin = _read(json, 'sellTaxMin', '1');

  static Exact _read(Json json, String key, String fallback) =>
      Exact.tryParse(jsonText(json[key])) ?? Exact.tryParse(fallback)!;

  final Exact feeRate, feeDiscount, feeMinLot, feeMinOdd;
  final Exact taxStock, taxEtf, taxWarrant, taxMin;

  static final _lot = Exact.of(1000);
  static final _dayTradeRate = Exact.of(0.0015);
  static final _bondEtf = RegExp(r'^00[0-9]{2,4}[BCD]$');

  /// 無條件捨去到元，再套用最低金額。美股沒有手續費與稅。
  static Exact _charge(Exact raw, bool us, Exact minimum) =>
      us || !raw.isPositive ? Exact.zero : raw.floor.max(minimum);

  Exact fee(Exact shares, Exact price, {required bool us}) => _charge(
    shares * price * feeRate * feeDiscount,
    us,
    shares < _lot ? feeMinOdd : feeMinLot,
  );

  Exact tax(
    Exact shares,
    Exact price, {
    required Holding stock,
    required String date,
    bool dayTrade = false,
  }) {
    if (_bondExempt(stock, date)) return Exact.zero;
    final rate = switch (stock.type) {
      'etf' => taxEtf,
      'warrant' => taxWarrant,
      'stock' when dayTrade && canDayTrade(stock, date) => _dayTradeRate,
      _ => taxStock,
    };
    return _charge(shares * price * rate, stock.us, taxMin);
  }

  /// 債券 ETF 停徵證交稅。主動式（代號 D 結尾）2027 年起才適用。
  static bool _bondExempt(Holding stock, String date) =>
      stock.type == 'etf' &&
      _bondEtf.hasMatch(stock.symbol) &&
      _within(
        date,
        stock.symbol.endsWith('D') ? '2027-01-01' : '2017-01-01',
        '2036-12-31',
      );

  /// 只有優惠期間內的台股一般股票可以記成現股當沖。
  static bool canDayTrade(Holding stock, String date) =>
      !stock.us &&
      stock.type == 'stock' &&
      _within(date, '2017-04-28', '2027-12-31');

  static bool _within(String date, String from, String until) =>
      date.compareTo(from) >= 0 && date.compareTo(until) <= 0;
}

/// 還沒找到對應買進的配股。
class _Gift {
  _Gift(this.row) : left = Exact.of(row.shares);

  final StockDividend row;
  Exact left;

  static final _near = Exact.of(0.001);

  void take(Exact shares) {
    left = left - shares;
    if (left < _near) left = Exact.zero;
  }

  bool same(StockTrade t) {
    final gap = left - Exact.of(t.shares);
    return t.dividendId.isEmpty &&
        row.date == t.date &&
        left.isPositive &&
        gap < _near &&
        -gap < _near;
  }
}

class _Move {
  _Move(this.date, this.sell, this.shares, this.price, this.costs, [this.row]);

  final String date;
  final bool sell;
  final Exact shares, price;

  /// 買進的手續費，或賣出的手續費加稅。
  final Exact costs;

  /// 是哪一筆紀錄，配股與試算中的賣出沒有。
  final StockTrade? row;
}

class _Lot {
  _Lot(this.shares, this.price, this.fee);

  Exact shares, fee;
  final Exact price;
}

/// 一檔股票的買賣紀錄，用來回答「那天有幾股」和「賣掉大約賺賠多少」。
///
/// 規則和伺服器 `fifo.go`、`holdings.go`、`unbooked.go` 相同：先進先出、
/// 同一天持股不足時先算買進、沒有對應買進的配股當成單價 0 的買進。
class TradeBook {
  /// [skip] 是正在編輯的那一筆，算的時候當成沒有。
  TradeBook(
    Iterable<StockTrade> trades,
    Iterable<StockDividend> dividends, {
    String skip = '',
  }) {
    // 清單是新的在前；同一天要照記下來的先後。
    final all = [...trades]..sort((a, b) {
      final day = a.date.compareTo(b.date);
      return day != 0 ? day : _made(a, b);
    });
    final gifts = _unbooked(all, dividends);
    _moves = _byDate([
      for (final t in all)
        if (t.id != skip) _move(t),
      ...gifts,
    ]);
  }

  late final List<_Move> _moves;

  static int _made(StockTrade a, StockTrade b) {
    final made = a.createdAt.compareTo(b.createdAt);
    return made != 0 ? made : a.id.compareTo(b.id);
  }

  static _Move _move(StockTrade t) => _Move(
    t.date,
    t.sell,
    Exact.of(t.shares),
    Exact.of(t.price),
    Exact.of(t.fee) + (t.sell ? Exact.of(t.tax) : Exact.zero),
    t,
  );

  /// 依日期排，同一天維持原本的先後。
  static List<_Move> _byDate(List<_Move> moves) {
    final order = [for (final (i, move) in moves.indexed) (i, move)]
      ..sort((a, b) {
        final day = a.$2.date.compareTo(b.$2.date);
        return day != 0 ? day : a.$1 - b.$1;
      });
    return [for (final (_, move) in order) move];
  }

  static List<_Move> _unbooked(
    List<StockTrade> trades,
    Iterable<StockDividend> dividends,
  ) {
    final open = [
      for (final d in dividends)
        if (d.shares > 0) _Gift(d),
    ]..sort((a, b) {
        final day = a.row.date.compareTo(b.row.date);
        return day != 0 ? day : a.row.id.compareTo(b.row.id);
      });
    final free = <StockTrade>[];
    for (final t in trades) {
      if (t.sell || t.price != 0) continue;
      final linked = open.where((d) => d.row.id == t.dividendId).firstOrNull;
      if (linked == null) {
        free.add(t);
      } else {
        linked.take(Exact.of(t.shares));
      }
    }
    var spare = Exact.zero;
    for (final t in free) {
      final match = open.where((d) => d.same(t)).firstOrNull;
      if (match != null) {
        match.left = Exact.zero;
      } else if (t.note.contains('[SYNTH] 股票股利') ||
          t.note.contains('股票股利配發')) {
        spare += Exact.of(t.shares);
      }
    }
    final out = <_Move>[];
    for (final d in open) {
      final used = spare.min(d.left);
      spare -= used;
      d.take(used);
      if (d.left.isPositive) {
        out.add(_Move(d.row.date, false, d.left, Exact.zero, Exact.zero));
      }
    }
    return out;
  }

  /// [date] 當天收盤的股數。
  Exact sharesAt(String date) {
    var held = Exact.zero;
    for (final move in _moves) {
      if (move.date.compareTo(date) > 0) break;
      held = move.sell ? held - move.shares : held + move.shares;
    }
    return held;
  }

  /// 在 [date] 最多能賣幾股：那天的持股，而且之後每一天都不能變成負的。
  Exact sellableAt(String date) {
    var most = sharesAt(date);
    var held = Exact.zero;
    for (final (i, move) in _moves.indexed) {
      held = move.sell ? held - move.shares : held + move.shares;
      final closes = i + 1 == _moves.length || _moves[i + 1].date != move.date;
      if (closes && move.date.compareTo(date) > 0) most = most.min(held);
    }
    return most.max(Exact.zero);
  }

  /// 在 [date] 用 [price] 賣掉 [shares] 股，扣掉 [costs] 後賺賠多少，以及那批的成本。
  /// 股數超過持股時是 null。
  ///
  /// [editing] 是正在修改的那一筆，同一天有好幾筆時留在原本的順序。
  ({Exact profit, Exact cost})? sale(
    String date,
    Exact shares,
    Exact price,
    Exact costs, {
    StockTrade? editing,
  }) {
    if (!shares.isPositive || shares > sharesAt(date)) return null;
    final selling = _Move(date, true, shares, price, costs);
    final at = _moves.indexWhere((move) {
      final day = move.date.compareTo(date);
      if (day != 0 || editing == null) return day > 0;
      return move.row == null || _made(move.row!, editing) > 0;
    });
    final before = at < 0 ? _moves.length : at;
    for (final (move, sale) in _sales([
      ..._moves.take(before),
      selling,
      ..._moves.skip(before),
    ])) {
      if (identical(move, selling)) return sale;
    }
    return null;
  }

  /// 每一筆賣出的賺賠，鍵是紀錄的 id。
  late final Map<String, num> profits = {
    for (final (move, sale) in _sales(_moves))
      if (move.row case final row?) row.id: sale.profit.toNum(),
  };

  static Iterable<(_Move, ({Exact profit, Exact cost}))> _sales(
    List<_Move> moves,
  ) sync* {
    final lots = <_Lot>[];
    for (final move in _settled(moves)) {
      if (!move.sell) {
        lots.add(_Lot(move.shares, move.price, move.costs));
        continue;
      }
      final cost = _consume(lots, move.shares);
      yield (
        move,
        (profit: move.shares * move.price - move.costs - cost, cost: cost),
      );
    }
  }

  static Exact _consume(List<_Lot> lots, Exact shares) {
    var cost = Exact.zero;
    var remaining = shares;
    while (remaining.isPositive && lots.isNotEmpty) {
      final lot = lots.first;
      final used = remaining.min(lot.shares);
      final fee = lot.shares.isPositive
          ? lot.fee * used / lot.shares
          : Exact.zero;
      cost += used * lot.price + fee;
      lot
        ..fee = lot.fee - fee
        ..shares = lot.shares - used;
      remaining -= used;
      if (!lot.shares.isPositive) lots.removeAt(0);
    }
    return cost;
  }

  /// 賣出的股數超過當時的持股時，把同一天後面的買進移到前面。
  static List<_Move> _settled(List<_Move> moves) {
    final out = <_Move>[];
    final moved = <int>{};
    var held = Exact.zero;
    for (final (i, move) in moves.indexed) {
      if (moved.contains(i)) continue;
      if (move.sell) {
        for (
          var j = i + 1;
          move.shares > held && j < moves.length && moves[j].date == move.date;
          j++
        ) {
          if (moves[j].sell || moved.contains(j)) continue;
          moved.add(j);
          out.add(moves[j]);
          held += moves[j].shares;
        }
        held = (held - move.shares).max(Exact.zero);
      } else {
        held += move.shares;
      }
      out.add(move);
    }
    return out;
  }
}
