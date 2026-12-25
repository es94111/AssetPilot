import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../offline/connectivity_service.dart';

/// 一塊各自讀取的資料。一塊讀不到不影響其他塊，重讀失敗時留著上次的內容。
class Feed<T> extends ChangeNotifier {
  Feed(this._fetch) {
    ConnectivityService.instance.isOnline.addListener(_onConnectivity);
  }

  final Future<T> Function() _fetch;

  /// 測試時可以固定現在幾點。
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  T? data;

  /// 最近一次讀取的錯誤。[data] 可能還是上次的內容。
  Object? error;
  bool loading = false;

  /// 送出與收到最近一次內容的時間。
  DateTime? askedAt, savedAt;

  int _request = 0;
  bool _disposed = false;

  bool get waiting => data == null && error == null;

  @override
  void dispose() {
    _disposed = true;
    ConnectivityService.instance.isOnline.removeListener(_onConnectivity);
    super.dispose();
  }

  void _onConnectivity() {
    if (ConnectivityService.instance.online && error != null) {
      unawaited(load());
    }
  }

  Future<void> load() async {
    final request = ++_request;
    final asked = clock();
    loading = true;
    if (!_disposed) notifyListeners();
    try {
      final next = await _fetch();
      // 比較慢的舊回應不能蓋掉新的內容。
      if (_disposed || request != _request) return;
      data = next;
      askedAt = asked;
      savedAt = clock();
      error = null;
    } catch (e) {
      if (_disposed || request != _request) return;
      error = e;
    }
    loading = false;
    notifyListeners();
  }

  /// 伺服器剛回答了新的內容，先照它顯示，還在路上的舊回應不要。
  void put(T next) {
    _request++;
    data = next;
    error = null;
    loading = false;
    if (!_disposed) notifyListeners();
  }
}

Future<void> loadAll(Iterable<Feed<Object?>> feeds) =>
    [for (final feed in feeds) feed.load()].wait;
