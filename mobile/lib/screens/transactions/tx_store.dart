import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../api/transactions_api.dart';
import '../../models.dart';
import 'tx_filter.dart';

/// 交易清單的資料：目前條件下已經載入的每一頁，以及全部結果的合計。
class TxStore extends ChangeNotifier {
  TxStore(this._filter);

  static const pageSize = 50;
  static const _maxPageSize = 500; // 伺服器的上限

  TxFilter _filter;
  TxFilter get filter => _filter;

  List<Txn> items = const [];
  TxnSummary? summary;
  Map<String, num> dayExpenses = const {};
  int total = 0;

  /// 正在用新的條件讀取。畫面先保留舊的清單並變淡，不清成空白。
  bool loading = true;
  bool loadingMore = false;
  bool hasMore = false;
  Object? error;
  Object? moreError;

  /// 有沒有成功讀過。第一次讀取時顯示骨架。
  bool loaded = false;

  /// 上次重讀時剛記的、剛改的，清單會標出來。一次很多筆（匯入、批次修改）就不標，
  /// 全部都亮等於沒有標。
  Set<String> fresh = const {};
  static const _mostFresh = 3;

  /// 整本帳一筆交易都沒有，不只是這個月。
  bool blank = false;

  /// 畫面上寫的總筆數。舊的伺服器一筆轉帳算兩筆，全部讀完後直接數畫面上的列。
  int get shownTotal {
    if (hasMore) return total;
    final seen = <String>{};
    return items
        .where(
          (item) =>
              !(item.isTransfer && seen.contains(item.linkedId)) &&
              seen.add(item.id),
        )
        .length;
  }

  int _pages = 0;
  int _request = 0; // 只採用最後一次要求的結果
  bool _disposed = false;

  Future<void> apply(TxFilter next) {
    _filter = next;
    return load();
  }

  /// 從第一頁重新讀取。
  Future<void> load() async {
    final request = ++_request;
    loading = true;
    loadingMore = false;
    error = null;
    moreError = null;
    fresh = const {};
    _notify();
    try {
      final result = await _filter.fetch(page: 1, pageSize: pageSize);
      final none = await _isBlank(result.total);
      if (request != _request || _disposed) return;
      blank = none;
      _replace([result], pages: 1);
      loaded = true;
    } catch (failure) {
      if (request != _request || _disposed) return;
      error = failure;
      items = const [];
      summary = null;
      hasMore = false;
    }
    loading = false;
    _notify();
  }

  /// 這個月是空的，還是整本帳都沒有記過？問不到就當作只有這個月。
  Future<bool> _isBlank(int total) async {
    if (total > 0 || _filter.narrowed || _filter.reportShare) return false;
    if (!_filter.hasDates) return true;
    try {
      return (await const TxFilter().fetch(page: 1, pageSize: 1)).total == 0;
    } catch (_) {
      return false;
    }
  }

  /// 改過資料之後，把已經載入的範圍重讀一次，捲動位置不變。失敗時保留原本的內容。
  Future<bool> refresh() async {
    if (loading || !loaded || error != null) {
      await load();
      return error == null;
    }
    final request = ++_request;
    loadingMore = false;
    final want = math.max(1, _pages) * pageSize;
    try {
      final results = [
        for (var page = 1; (page - 1) * _maxPageSize < want; page++)
          await _filter.fetch(
            page: page,
            pageSize: want > _maxPageSize ? _maxPageSize : want,
          ),
      ];
      final none = await _isBlank(results.first.total);
      if (request != _request || _disposed) return true;
      blank = none;
      final size = want > _maxPageSize ? _maxPageSize : want;
      final newest = items.fold<num>(0, (at, tx) => math.max(at, tx.updatedAt));
      _replace(results, pages: (results.length * size) ~/ pageSize);
      fresh = _changedSince(newest);
      moreError = null;
      _notify();
      return true;
    } catch (_) {
      if (request == _request) _notify();
      return false;
    }
  }

  Future<void> more() async {
    if (loading || loadingMore || !hasMore) return;
    final request = _request;
    loadingMore = true;
    moreError = null;
    _notify();
    try {
      final result = await _filter.fetch(page: _pages + 1, pageSize: pageSize);
      if (request != _request || _disposed) return;
      final known = {for (final item in items) item.id};
      items = [
        ...items,
        ..._parse(result.items).where((item) => !known.contains(item.id)),
      ];
      _pages += 1;
      // 只剩最後一頁時，API 會把超出範圍的頁數改成最後一頁。
      hasMore = result.page == _pages && _pages < result.pages;
      _summarize(result.total, result.summary, keep: true);
    } catch (failure) {
      if (request != _request || _disposed) return;
      moreError = failure;
    }
    loadingMore = false;
    _notify();
  }

  /// 修改時間比原本清單裡的每一筆都新。刪除後從下一頁補上來的舊交易不算。
  Set<String> _changedSince(num newest) {
    final ids = {
      for (final item in items)
        if (item.updatedAt > newest) item.id,
    };
    return ids.length > _mostFresh ? const {} : ids;
  }

  /// 伺服器已經刪掉、畫面也收好了，不等重讀就先拿掉。
  void drop(Set<String> ids) {
    items = [
      for (final item in items)
        if (!ids.contains(item.id)) item,
    ];
    _notify();
  }

  void _replace(List<TransactionPage> results, {required int pages}) {
    final seen = <String>{};
    items = [
      for (final result in results)
        for (final item in _parse(result.items))
          if (seen.add(item.id)) item,
    ];
    _pages = pages;
    dayExpenses = const {};
    for (final result in results) {
      _summarize(result.total, result.summary, keep: true);
    }
    hasMore = results.last.pages > results.last.page;
  }

  void _summarize(int count, Object? json, {required bool keep}) {
    total = count;
    summary = TxnSummary.fromJson(json);
    dayExpenses = {if (keep) ...dayExpenses, ...?summary?.dayExpenses};
  }

  List<Txn> _parse(List<dynamic> rows) => [
    for (final row in rows) Txn.fromJson((row as Map).cast<String, dynamic>()),
  ];

  /// 找轉帳的另一筆、手續費或原交易。沒有載入時是 null。
  Txn? linkedOf(Txn item) => item.linkedId.isEmpty
      ? null
      : items.where((other) => other.id == item.linkedId).firstOrNull;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
