import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../../ledger_changes.dart';
import '../../ledger_clock.dart';
import '../../offline/connectivity_service.dart';

/// 「規劃」每一頁的資料：讀取、失敗時留著上次的內容、帳目變了或換日時重讀。
abstract class PlanSource<T> extends ChangeNotifier {
  final api = ApiClient.instance;
  T? data;
  DateTime? savedAt;
  bool loading = false;

  /// 最近一次讀取的錯誤。[data] 可能還是上次的內容。
  Object? error;

  int _request = 0;
  bool _started = false;
  bool _disposed = false;

  /// 開始讀的時候帳目改到第幾次。之後沒有再改過，就不用再讀一次。
  int _seen = -1;

  Future<T> fetch();

  /// 開始讀的時候是 [ledger]，現在這一頁還在、也還是同一本帳。
  @protected
  bool stillOn(String ledger) => !_disposed && api.activeLedgerId == ledger;

  /// 第一次要看這一頁時才開始讀。
  void start() {
    if (_started) return;
    _started = true;
    ConnectivityService.instance.isOnline.addListener(_onConnectivity);
    ledgerRevision.addListener(_onLedger);
    LedgerClock.day.addListener(onNewDay);
    unawaited(load());
  }

  @override
  void dispose() {
    _disposed = true;
    if (_started) {
      ConnectivityService.instance.isOnline.removeListener(_onConnectivity);
      ledgerRevision.removeListener(_onLedger);
      LedgerClock.day.removeListener(onNewDay);
    }
    super.dispose();
  }

  @protected
  void changed() {
    if (!_disposed) notifyListeners();
  }

  void _onConnectivity() {
    if (ConnectivityService.instance.online && error != null) {
      unawaited(load());
    }
  }

  void _onLedger() {
    if (_seen != ledgerChanges.value) unawaited(load());
  }

  @protected
  void onNewDay() => unawaited(load());

  /// 讀到的內容剛換掉時呼叫，用來更新桌面小工具。
  @protected
  void loaded(T data) {}

  Future<void> load() async {
    final request = ++_request;
    final ledger = api.activeLedgerId;
    _seen = ledgerChanges.value;
    loading = true;
    changed();
    try {
      final next = await fetch();
      // 比較慢的舊回應、別本帳的內容，都不能放進來。
      if (_disposed || request != _request) return;
      if (api.activeLedgerId != ledger) return unawaited(load());
      data = next;
      savedAt = DateTime.now();
      error = null;
      loaded(next);
    } catch (e) {
      if (_disposed || request != _request) return;
      error = e;
      _seen = -1;
    }
    loading = false;
    changed();
  }

  /// 換成別的內容（例如別的月份）：先丟掉畫面上的，再重新讀。
  @protected
  void reset([T? known, DateTime? at]) {
    data = known;
    savedAt = at;
    error = null;
    unawaited(load());
  }
}

/// 連不上，和伺服器有回應但出錯，說明不一樣。
bool planOffline(Object? error) =>
    !ConnectivityService.instance.online ||
    (error is ApiException && error.statusCode == 0);
