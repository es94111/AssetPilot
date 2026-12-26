import '../../api/stocks_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_changes.dart';
import '../../ledger_clock.dart';
import '../../offline/connectivity_service.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../../ui/ui.dart' show formatMoney;
import '../add/plain_error.dart';
import 'exact.dart';
import 'invest_models.dart';
import 'invest_text.dart';
import 'record_saver.dart' show RecordSaver;
import 'trade_math.dart';

/// 一次刪好幾筆買賣。伺服器整批檢查，有一筆不行就全部都不刪。
///
/// 做法和網頁的 `BatchDelete.tsx` 相同：送出以前先看帳上現在的內容，別處改過就
/// 停下來，已經不在的當成刪好了，所以重複按結果也一樣。
class TradeRemoval {
  TradeRemoval(
    this.trades, {
    required this.ledgerId,
    this.wait = const Duration(milliseconds: 1500),
  });

  final List<StockTrade> trades;

  /// 這幾筆是哪一本帳的。
  final String ledgerId;

  /// 沒收到回應、又查到都還在時，隔多久再查一次。伺服器可能還在刪。
  final Duration wait;

  final _api = ApiClient.instance;
  final _login = _loginNow();

  static (int, bool) _loginNow() =>
      (ApiClient.instance.loginCount, ApiClient.instance.isLoggedIn);

  /// 有一次送出後，還不知道結果。
  bool _unsure = false;

  /// 確定都不在帳上了才會正常結束，其他的都丟出 [AddRefusal]，說明可以直接給人看。
  Future<void> run() => _api.inLedger(ledgerId, _run);

  Future<void> _run() async {
    _sameBook();
    final List<StockTrade> now;
    try {
      now = await _read();
    } catch (error) {
      if (_unsure) throw _say('BatchUnsure');
      if (RecordSaver.refused(error)) throw AddRefusal(plainError(error));
      throw _say(
        ConnectivityService.instance.online ? 'BatchNotSent' : 'BatchOffline',
      );
    }
    final byId = {for (final trade in now) trade.id: trade};
    final left = [
      for (final trade in trades)
        if (byId.containsKey(trade.id)) trade,
    ];
    if (left.any((trade) => byId[trade.id]!.content != trade.content)) {
      ledgerChanges.value++; // 後面的清單要換成現在的內容
      throw AddRefusal(trKey('uiInvestTradesChanged'));
    }
    if (left.isEmpty) {
      ledgerChanges.value++; // 沒有送出，要自己通知其他頁
      return;
    }
    _sameBook();
    final ids = [for (final trade in left) trade.id];
    try {
      await _api.deleteStockTrades(ids);
    } catch (error) {
      if (!RecordSaver.refused(error)) return _confirm(ids.toSet());
      _unsure = false;
      throw AddRefusal(await _reason(error as ApiException, now, ids.toSet()));
    }
  }

  /// 換了帳本或換了人，就不能再送。
  void _sameBook() {
    if (_login != _loginNow()) {
      throw AddRefusal(trKey('mobileLegacyYourSessionExpiredSignInAgain'));
    }
    if (!isSameLedger(ledgerId, _api.activeLedgerId)) {
      throw _say('BatchLedger');
    }
  }

  static AddRefusal _say(String name, [Map<String, Object?>? vars]) =>
      AddRefusal(investText(name, vars));

  Future<List<StockTrade>> _read() async =>
      jsonRows(await _api.allStockTrades(), StockTrade.fromJson);

  /// 沒收到明確的回應，看帳上還在不在。
  Future<void> _confirm(Set<String> ids) async {
    _unsure = true;
    for (var last = false; ; last = true) {
      final int left;
      try {
        left = (await _read()).where((trade) => ids.contains(trade.id)).length;
      } catch (_) {
        throw _say('BatchUnsure');
      }
      if (left == 0) {
        // 沒收到回應時其他頁已經重讀過，那時可能還沒刪完，要再讀一次。
        ledgerChanges.value++;
        return;
      }
      if (last) throw _say('BatchStill', {'count': formatMoney(left)});
      await Future<void>.delayed(wait);
    }
  }

  /// 伺服器為什麼不刪，以及卡在哪幾筆。
  Future<String> _reason(
    ApiException error,
    List<StockTrade> now,
    Set<String> ids,
  ) async {
    if (error.statusCode == 403 && error.code != ApiException.ledgerGone) {
      return trKey('uiInvestSaveForbidden');
    }
    final reason = plainError(error);
    if (error.statusCode != 400) return reason;
    var stuck = const <String>[];
    try {
      final dividends = jsonRows(
        await _api.stockDividends().timeout(const Duration(seconds: 8)),
        StockDividend.fromJson,
      );
      stuck = stuckTrades(now, dividends, ids);
    } catch (_) {
      // 讀不到股利就算不準，只寫伺服器說的原因。
    }
    return [reason, ...stuck, investText('BatchKept')].join('\n');
  }
}

/// 拿掉 [ids] 之後會卡住的股票，一檔一句：選了幾筆買進、哪一天不夠賣。
///
/// 伺服器只說日期，沒有說是哪一檔。規則和伺服器的 `delete.go`、`holdings.go`
/// 相同，順序也是先看現股當沖，再看每天的股數。
List<String> stuckTrades(
  List<StockTrade> trades,
  List<StockDividend> dividends,
  Set<String> ids,
) {
  final today = LedgerClock.today();
  final stocks = <String, List<StockTrade>>{};
  for (final trade in trades) {
    (stocks[trade.stockId] ??= []).add(trade);
  }
  String line(String name, StockTrade trade, String date, int count) =>
      investText(name, {
        'name': trade.name.isEmpty ? trade.symbol : trade.name,
        'date': shortDay(DateTime.parse(date), today),
        'count': formatMoney(count),
      });
  final dayTrades = <String>[], short = <String>[];
  for (final own in stocks.values) {
    final buys = [
      for (final trade in own)
        if (!trade.sell && ids.contains(trade.id)) trade,
    ];
    if (buys.isEmpty) continue;
    final rest = [
      for (final trade in own)
        if (!ids.contains(trade.id)) trade,
    ];
    for (final date in {for (final buy in buys) buy.date}) {
      final same = buys.where((buy) => buy.date == date);
      if ({for (final buy in same) buy.accountId}
          .any((account) => _uncovered(rest, date, account))) {
        dayTrades.add(line('BatchDayTrade', own.first, date, same.length));
      }
    }
    final gifts = dividends.where((d) => d.stockId == own.first.stockId);
    final before = TradeBook(own, gifts), after = TradeBook(rest, gifts);
    final days = {for (final t in own) t.date}.toList()..sort();
    for (final day in days) {
      final held = after.sharesAt(day);
      if (!held.isNegative || held >= before.sharesAt(day)) continue;
      final early = buys.where((buy) => buy.date.compareTo(day) <= 0);
      short.add(line('BatchShort', own.first, day, early.length));
      break;
    }
  }
  final all = dayTrades.isNotEmpty ? dayTrades : short;
  return [
    ...all.take(3),
    if (all.length > 3)
      investText('BatchOthers', {'count': formatMoney(all.length - 3)}),
  ];
}

/// 留下來的現股當沖賣出，當天同一個帳戶的現款買進夠不夠。
bool _uncovered(List<StockTrade> rest, String date, String account) {
  var left = Exact.zero;
  var tagged = false;
  for (final t in rest) {
    if (t.date != date || t.accountId != account) continue;
    if (t.sell) {
      left -= Exact.of(t.shares);
      tagged = tagged || t.dayTrade;
    } else if (t.price > 0 && t.dividendId.isEmpty) {
      left += Exact.of(t.shares);
    }
  }
  return tagged && left.isNegative;
}
