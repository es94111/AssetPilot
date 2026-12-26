import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import 'invest_models.dart';
import 'invest_store.dart';
import 'trade_filter.dart';

/// 交易分頁現在看的是哪幾筆、選了哪幾筆。
///
/// 選到的一定是目前條件看得到的：條件一換就清掉，清單重讀後不在的自動移出，所以
/// 畫面上寫的筆數、金額和真正送出的相同。規則和網頁的 `useSelected.ts` 相同。
class TradeList extends ChangeNotifier {
  TradeList(this._store) {
    _ledger.addListener(stop);
  }

  final InvestStore _store;
  final _ledger = ApiClient.instance.activeLedgerChanges;

  /// null 是全部。
  bool? _sell;
  TradeFilter _filter = const TradeFilter();
  String _query = '';

  /// 按了「選取」。長按開始的多選，全部取消就結束，所以不算在這裡。
  bool _asked = false;
  final _ids = <String>{};

  bool? get sell => _sell;
  TradeFilter get filter => _filter;
  bool get filtered => _sell != null || !_filter.empty || _query.isNotEmpty;

  @override
  void dispose() {
    _ledger.removeListener(stop);
    super.dispose();
  }

  // ── 條件 ───────────────────────────────────────────────────

  void showSide(bool? sell) => _change(() => _sell = sell);
  void showOnly(TradeFilter filter) => _change(() => _filter = filter);

  /// 搜尋框的字變了。只有大小寫或前後空白不同時，看到的一樣，選取留著。
  void search(String text) {
    final words = text.trim().toLowerCase();
    if (words != _query) _change(() => _query = words);
  }

  void clear() => _change(() {
    _sell = null;
    _filter = const TradeFilter();
  });

  void _change(VoidCallback change) {
    change();
    stop();
  }

  // ── 看得到的 ───────────────────────────────────────────────

  Object? _source;
  List<StockTrade>? _rows;

  /// 符合條件的，新的在前。
  List<StockTrade> get rows {
    final all = _store.trades.data ?? const <StockTrade>[];
    if (_rows == null || !identical(all, _source)) {
      _source = all;
      _rows = [
        for (final t in all)
          if ((_sell == null || t.sell == _sell) &&
              _filter.matches(t) &&
              matchesStock(_query, t.name, t.symbol))
            t,
      ];
    }
    return _rows!;
  }

  // ── 選取 ───────────────────────────────────────────────────

  /// 可以選的。股利產生的買進只能從股利刪。
  List<StockTrade> get able => [
    for (final t in rows)
      if (!t.fromDividend) t,
  ];

  List<StockTrade> get picked => [
    for (final t in able)
      if (_ids.contains(t.id)) t,
  ];

  /// 檢視者不能選。剛換帳本、畫面還是上一本的內容時也不能。
  bool get canPick =>
      !_store.readOnly &&
      isSameLedger(ledgerId, ApiClient.instance.activeLedgerId) &&
      rows.any((t) => !t.fromDividend);

  bool get picking => canPick && (_asked || picked.isNotEmpty);
  bool has(StockTrade trade) => _ids.contains(trade.id);

  /// 清單是哪一本帳的。
  String get ledgerId => _store.trades.ledgerId;

  void start() {
    _asked = true;
    notifyListeners();
  }

  void stop() {
    _asked = false;
    _ids.clear();
    _rows = null;
    notifyListeners();
  }

  void toggle(StockTrade trade) {
    if (!canPick || trade.fromDividend) return;
    if (!_ids.remove(trade.id)) _ids.add(trade.id);
    notifyListeners();
  }

  /// 目前條件的全部，還沒捲到的也算。
  void pickAll() {
    _ids.addAll(able.map((t) => t.id));
    notifyListeners();
  }
}
