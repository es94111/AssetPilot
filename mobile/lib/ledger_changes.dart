import 'dart:async';

import 'package:flutter/foundation.dart';

/// 帳本裡的資料變了就加一：交易、帳戶、預算、固定收支、投資都算。
///
/// `ApiClient` 寫入成功或沒收到回應時會自己加，畫面不用再加。要重讀的畫面聽 [ledgerRevision]。
/// 桌面小工具由首頁跟著更新，其他頁不用管。
final ValueNotifier<int> ledgerChanges = ValueNotifier(0);

/// `ApiClient.inLedger` 用這個記住請求屬於哪本帳。
const ledgerZone = #assetpilotLedger;

/// 該重新讀取了。短時間內的多次 [ledgerChanges] 只算一次。
final ValueListenable<int> ledgerRevision = _LedgerRevision();

/// 有人在聽才計時，最後一個離開就取消，不會留下沒人要的計時器。
class _LedgerRevision extends ValueNotifier<int> {
  _LedgerRevision() : super(0);

  static const _window = Duration(milliseconds: 300);

  Timer? _timer;

  /// 寫入時可能固定在某一本帳（`ApiClient.inLedger`）。之後的重讀是看目前選的那本，
  /// 不能跟著固定。
  void _schedule() => _timer ??= runZoned(
    () => Timer(_window, () {
      _timer = null;
      value++;
    }),
    zoneValues: {ledgerZone: null},
  );

  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) ledgerChanges.addListener(_schedule);
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    ledgerChanges.removeListener(_schedule);
    _timer?.cancel();
    _timer = null;
  }
}
