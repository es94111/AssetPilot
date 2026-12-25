import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../../offline/connectivity_service.dart';
import '../../offline/offline_draft_core.dart' show newClientRef;
import '../add/ledger_pin.dart';
import '../add/plain_error.dart';
import 'invest_models.dart';
import 'invest_text.dart';

enum SavePhase {
  idle,
  saving,

  /// 送出了，但還不知道有沒有存好。這時欄位鎖住，只能再查一次。
  unsure,
}

/// 股票表單的存檔。
///
/// 沒收到明確的回應時（斷線、逾時、伺服器出錯、內容不是預期的格式），兩道保護
/// 讓重按不會變成兩筆：先查清單裡有沒有剛才那一筆，確定沒有才讓人再存一次；再
/// 送時用同一個識別碼，伺服器認得出是同一次。做法和網頁的 `saveOnce.ts` 相同。
class RecordSaver extends ChangeNotifier {
  RecordSaver(this.pin, {this.wait = const Duration(milliseconds: 1500)});

  final LedgerPin pin;

  /// 查不到時隔多久再查一次，伺服器可能還在寫。
  final Duration wait;

  SavePhase _phase = SavePhase.idle;
  SavePhase get phase => _phase;
  bool get locked => _phase != SavePhase.idle;
  bool get saving => _phase == SavePhase.saving;

  /// 沒有存成的原因，寫在存好的上面。
  String? notice;

  /// 是錯誤，還是只是要留意。
  bool wrong = false;

  /// 上次送出、還不確定的那一筆要怎麼找。
  Future<String?> Function()? _find;

  /// 找到的那一筆，之後只修改它。
  String? _earlier;

  /// 重送用的識別碼。存好後換新的，之後再存是另一筆。
  String _ref = newClientRef(Random.secure());

  /// 有一次送出後沒收到回應，那一筆可能晚一點才存好。這時不能換股票，否則會改
  /// 到別檔的紀錄。
  bool _tied = false;
  bool get tied => _tied;

  /// 上一次的修改送出了，但不知道有沒有改好。
  bool _changeUnsure = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _set(SavePhase phase, [String? text, bool error = false]) {
    _phase = phase;
    notice = text;
    wrong = error;
    if (!_disposed) notifyListeners();
  }

  void say(String? text, {bool error = true}) => _set(_phase, text, error);

  /// 伺服器看過內容後拒絕，確定沒有存。
  static bool refused(Object error) =>
      error is AddRefusal ||
      error is ApiException &&
          error.statusCode >= 400 &&
          error.statusCode < 500 &&
          error.statusCode != 408;

  /// 新增一筆，存好時回傳識別碼。[send] 要把收到的識別碼放進內容的 `clientRef`。
  ///
  /// [find] 找清單裡和這次內容相同、而且之前沒有的那一筆，沒有時是 null。
  /// 上一次送出的其實有存到時，不再新增，改用 [update] 換成現在的內容。
  Future<String?> create(
    Future<Json> Function(String ref) send,
    Future<String?> Function() find, {
    Future<void> Function(String id)? update,
  }) => _run(() async {
    if (_find != null && _earlier == null) {
      // 上次查過沒有，但伺服器可能晚一點才寫完，再送以前一定再查一次。
      try {
        _earlier = await _find!();
      } catch (_) {
        throw const _Unsure();
      }
    }
    if (await _rewrite(update) case final id?) return id;
    _find = null;
    final connected = ConnectivityService.instance.online;
    try {
      final reply = await send(_ref);
      final id = jsonText(reply['id']);
      if (id.isNotEmpty) {
        if (reply['inserted'] != false) return id;
        // 查的時候還沒寫完、送出時才寫好的那一筆，內容可能是之前的。
        _earlier = id;
      }
    } catch (error) {
      if (refused(error)) rethrow;
      if (error is ApiException && error.statusCode == 0 && !connected) {
        throw const _NotSent();
      }
    }
    if (_earlier != null) {
      return await _rewrite(update) ?? (throw const _Absent());
    }
    _find = find;
    _tied = true;
    return _look(2);
  });

  /// 把上一次存到的那一筆換成現在的內容。沒有那一筆，或後來又被刪掉時回傳
  /// null，要重新新增。
  Future<String?> _rewrite(Future<void> Function(String id)? update) async {
    final id = _earlier;
    if (id == null) return null;
    try {
      await update?.call(id);
      return id;
    } catch (error) {
      if (error is ApiException && error.statusCode == 404) {
        _earlier = null;
        return null;
      }
      if (refused(error)) rethrow;
      throw const _ChangeUnsure();
    }
  }

  /// 不確定時按「再查一次」。
  Future<String?> recheck() => _run(() => _look(1));

  /// 修改或刪除。重做一次結果相同，所以沒收到回應時只要確認結果。
  ///
  /// [verify] 讀一次現在的內容，回傳是不是已經改好。[before] 在送出以前看打開
  /// 之後有沒有在別的地方改過（false）或刪掉（null），有的話不蓋掉別人的。
  Future<bool> change(
    Future<void> Function() send,
    Future<bool> Function() verify, {
    Future<bool?> Function()? before,
  }) async {
    final done = await _run(() async {
      final connected = ConnectivityService.instance.online;
      if (before != null) {
        final bool? same;
        try {
          same = await before();
          // 上一次其實已經改好的話，內容本來就會不同。
          if (same != true && await verify()) return 'ok';
        } catch (error) {
          if (refused(error)) rethrow;
          if (_changeUnsure) throw const _ChangeUnsure();
          if (!connected) throw const _NotSent();
          rethrow;
        }
        if (same != true) {
          throw AddRefusal(
            investText(same == null ? 'Gone' : 'ChangedElsewhere'),
          );
        }
      }
      try {
        await send();
        return 'ok';
      } catch (error) {
        if (refused(error)) rethrow;
        if (error is ApiException && error.statusCode == 0 && !connected) {
          if (_changeUnsure) throw const _ChangeUnsure();
          throw const _NotSent();
        }
      }
      try {
        if (await verify()) return 'ok';
      } catch (_) {
        throw const _ChangeUnsure();
      }
      throw const _Absent();
    });
    return done != null;
  }

  Future<String> _look(int tries) async {
    for (var attempt = 1; ; attempt++) {
      final String? id;
      try {
        id = await _find!();
      } catch (_) {
        throw const _Unsure();
      }
      if (id != null) return id;
      if (attempt >= tries) throw const _Absent();
      await Future<void>.delayed(wait);
    }
  }

  Future<String?> _run(Future<String?> Function() work) async {
    if (saving) return null;
    _set(SavePhase.saving);
    try {
      final id = await pin.run(work);
      _find = null;
      _earlier = null;
      _tied = false;
      _ref = newClientRef(Random.secure());
      _set(SavePhase.idle);
      return id;
    } on _Unsure {
      _set(SavePhase.unsure, investText('SaveUnsure'));
    } on _ChangeUnsure {
      _changeUnsure = true;
      _set(SavePhase.idle, investText('ChangeUnsure'));
    } on _Absent {
      _changeUnsure = false;
      _set(SavePhase.idle, investText('SaveAbsent'));
    } on _NotSent {
      _set(SavePhase.idle, investText('SaveOffline'), true);
    } catch (error) {
      // 送出以前就停下來了，例如先查的那次沒有讀到。
      _set(
        SavePhase.idle,
        refused(error) ? plainError(error) : investText('SaveNotSent'),
        true,
      );
    }
    return null;
  }
}

class _Unsure implements Exception {
  const _Unsure();
}

class _ChangeUnsure implements Exception {
  const _ChangeUnsure();
}

class _Absent implements Exception {
  const _Absent();
}

class _NotSent implements Exception {
  const _NotSent();
}
