import 'dart:async';

import '../../api_client.dart';
import '../../offline/offline_draft_core.dart';
import '../../offline/offline_draft_service.dart';

/// 打開記一筆時的帳本與使用者。之後 App 換了帳本，這一筆仍屬於原本那本。
///
/// 帳戶與分類都是那本帳的，送到別本帳不是失敗就是記錯。所以這個畫面的讀取、
/// 送出、照片、草稿與「上次沒存」都經過這裡。
class LedgerPin {
  LedgerPin()
    : ledgerId = ApiClient.instance.activeLedgerId,
      _session = ApiClient.instance.captureSession(),
      _readOnly = ApiClient.instance.activeLedgerReadOnly,
      knownUser = OfflineDraftService.instance.userId,
      _owner = OfflineDraftService.instance.ownerKey();

  final String ledgerId;
  final ApiSession _session;

  /// 打開時已經知道的使用者，還不知道時是空字串。
  final String knownUser;
  final Future<String> _owner;
  bool _readOnly;

  /// App 目前還在同一本帳。
  bool get current => isSameLedger(ledgerId, ApiClient.instance.activeLedgerId);

  /// 個人帳本。桌面小工具只顯示個人帳本的數字。
  bool get personal => isPersonalLedgerId(ledgerId);

  /// 換到別本帳以後，沿用離開時的權限；伺服器仍會再檢查一次。
  bool get readOnly {
    if (current) _readOnly = ApiClient.instance.activeLedgerReadOnly;
    return _readOnly;
  }

  /// 內容存在手機裡時的主人。打開時還不知道是誰，確認後會換成使用者的識別碼。
  Future<String> owner() async =>
      OfflineDraftService.instance.resolveOwner(await _owner);

  /// 只是順便存的內容用這個：手機的加密儲存沒有回應時回傳 null，不擋住記帳。
  Future<String?> ownerSoon() {
    final answer = Completer<String?>();
    void give(String? owner) {
      if (!answer.isCompleted) answer.complete(owner);
    }

    final timer = Timer(const Duration(milliseconds: 800), () => give(null));
    _waiting.add(timer);
    owner().then(give, onError: (_) => give(null)).whenComplete(() {
      timer.cancel();
      _waiting.remove(timer);
    });
    return answer.future;
  }

  final Set<Timer> _waiting = {};

  /// 畫面關掉後不用再計時。還在等的內容，等到主人後照樣存好。
  void close() {
    for (final timer in _waiting) {
      timer.cancel();
    }
  }

  /// [action] 裡的請求都送到這本帳。
  T run<T>(T Function() action) =>
      ApiClient.instance.inLedger(ledgerId, action, session: _session);
}
