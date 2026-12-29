import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../offline/offline_draft_core.dart' show newClientRef;
import '../add/plain_error.dart';
import 'plan_source.dart';

/// 打開表單時固定下來的帳本。之後 App 換了帳本，內容仍屬於原本那本。
class PlanLedger {
  PlanLedger() : id = ApiClient.instance.activeLedgerId;

  final String id;
  final api = ApiClient.instance;
  final _session = ApiClient.instance.captureSession();

  T run<T>(T Function() action) => api.inLedger(id, action, session: _session);
}

/// 存了以後怎麼樣。
enum PlanSaved {
  saved,

  /// 別的裝置剛改過，什麼都還沒存。
  conflict,

  /// 要改或要刪的那一筆已經不在了。
  gone,
}

/// 不知道伺服器有沒有做完。畫面要說「還不確定」，不能說存好或沒存。
class PlanUnsure implements Exception {
  const PlanUnsure();
}

/// 沒有收到回應、5xx、200 但不是 JSON，都可能已經寫進去了；4xx 才確定沒有。
bool planUncertain(Object error) => switch (error) {
  ApiException(:final statusCode) =>
    statusCode < 400 || statusCode >= 500 || statusCode == 408,
  AddRefusal() => false,
  _ => true,
};

/// 存檔失敗時寫在表單上的話。
String planSaveError(Object error) => error is PlanUnsure
    ? trKey('uiAppPlanUnsure')
    : planUncertain(error)
    // 送出以前就讀不到，確定沒有存。
    ? trKey(planOffline(error) ? 'uiAppPlanNotSent' : 'uiAddServerBusy')
    : plainError(error);

/// 新增一筆，再按幾次都只有一筆，內容是最後送出的那一次。
///
/// 送出前先記下帳上有哪些，沒收到回應時重讀一次，多出一樣的那筆就是存好了。
/// 上一次可能晚一點才存好，所以再送時帶同一個識別碼（[extra]），伺服器認得出是同一次。
class PlanCreate<T> {
  PlanCreate({
    required this.list,
    required this.idOf,
    required this.same,
    this.version,
  });

  final Future<List<T>> Function() list;
  final String Function(T item) idOf;

  /// 這一筆是不是剛才要新增的內容。
  final bool Function(T item, Map<String, dynamic> body) same;

  /// 帳上這一筆的修改時間。沒有給就不核對。
  final num Function(T item)? version;

  final _ref = newClientRef(Random.secure());
  int _at = 0;
  Set<String>? _before;

  /// 送出過、但不知道結果的內容，新增和修改都算。
  final _sent = <Map<String, dynamic>>[];

  /// 上次其實存好的那一筆。
  String? _landed;
  num? _seen;

  /// 這次要跟內容一起送的：識別碼、送出的時間，修改時還有看到的版本。
  /// 時間用來分辨先後，先送的晚到時伺服器不會蓋回舊的內容。
  Map<String, dynamic> get extra => {
    'clientRef': _ref,
    'clientRefAt': _at,
    'expectedUpdatedAt': ?_seen,
  };

  Future<PlanSaved> run(
    Map<String, dynamic> body, {
    required Future<void> Function() post,
    required Future<void> Function(String id) put,
  }) async {
    final List<T> now;
    try {
      now = await list();
    } catch (_) {
      if (_sent.isEmpty) rethrow; // 這次什麼都還沒送出
      throw const PlanUnsure();
    }
    _before ??= {for (final item in now) idOf(item)};
    if (_find(now) case final landed?) return _replace(landed, body, put);
    _landed = null;

    if (await _send(body, null, post)) {
      if (!_mixed(body)) return PlanSaved.saved;
      // 之前送過別的內容，伺服器可能是認出上次的那一筆，要看過帳上的內容才算數。
      final landed = _find(await _reread());
      if (landed == null) throw const PlanUnsure();
      return same(landed, body) ? PlanSaved.saved : _replace(landed, body, put);
    }
    if ((await _reread()).any((item) => _isNew(item) && same(item, body))) {
      return PlanSaved.saved;
    }
    // 伺服器可能還在處理，所以仍然說不確定；再按一次時會先找有沒有存進去。
    throw const PlanUnsure();
  }

  /// 把上次存好的那一筆換成 [body]。
  Future<PlanSaved> _replace(
    T landed,
    Map<String, dynamic> body,
    Future<void> Function(String id) put,
  ) async {
    final id = _landed = idOf(landed);
    // 只要送過別的內容，改回原本的也要送：帳上看起來一樣，上次的修改可能還在路上。
    if (!_mixed(body)) return PlanSaved.saved;
    for (var tries = 1; ; tries++) {
      final seen = version?.call(landed) ?? 0;
      try {
        // 很舊的資料沒有修改時間，不送。
        if (await _send(body, seen > 0 ? seen : null, () => put(id))) {
          return PlanSaved.saved;
        }
      } on ApiException catch (error) {
        // 讀完到送出之間換了版本，例如自動入帳，或上一次的修改才剛做完。
        final latest = _changed(error) && tries < _tries
            ? _find(await _reread())
            : null;
        if (latest == null) rethrow;
        landed = latest;
        continue;
      }
      final after = _find(await _reread());
      if (after != null &&
          version != null &&
          version!(after) != seen &&
          same(after, body)) {
        return PlanSaved.saved;
      }
      throw const PlanUnsure();
    }
  }

  /// 送出一次。false 是不知道有沒有做完，伺服器拒絕時丟出原本的錯誤。
  Future<bool> _send(
    Map<String, dynamic> body,
    num? seen,
    Future<void> Function() work,
  ) async {
    _at = max(_at + 1, DateTime.now().millisecondsSinceEpoch);
    _seen = seen;
    try {
      await work();
      return true;
    } catch (error) {
      if (!planUncertain(error)) rethrow;
      _sent.add(body);
      return false;
    }
  }

  Future<List<T>> _reread() async {
    try {
      return await list();
    } catch (_) {
      throw const PlanUnsure(); // 還是連不上
    }
  }

  bool _mixed(Map<String, dynamic> body) =>
      _sent.any((other) => !mapEquals(other, body));

  bool _isNew(T item) => !_before!.contains(idOf(item));

  T? _find(List<T> items) => items
      .where(
        (item) => _landed != null
            ? idOf(item) == _landed
            : _isNew(item) && _sent.any((body) => same(item, body)),
      )
      .firstOrNull;
}

/// 一種資料怎麼讀、怎麼存。
class PlanTable<T> {
  const PlanTable({
    required this.list,
    required this.idOf,
    required this.version,
    required this.bodyOf,
    required this.same,
    required this.put,
    required this.delete,
  });

  final Future<List<T>> Function() list;
  final String Function(T item) idOf;
  final num Function(T item) version;

  /// 帳上這一筆寫成送出的樣子，用來看別人有沒有改過。
  final Map<String, dynamic> Function(T item) bodyOf;

  /// 帳上的內容已經和要存的一樣。
  final bool Function(T item, Map<String, dynamic> body) same;
  final Future<void> Function(String id, Map<String, dynamic> body) put;
  final Future<void> Function(String id, {num? expectedUpdatedAt}) delete;

  Future<T?> _find(String id) async =>
      (await list()).where((item) => idOf(item) == id).firstOrNull;

  /// 自動入帳也會換版本，內容一樣就不算別人改過。
  bool _untouched(T now, T opened) =>
      version(now) == version(opened) || same(now, bodyOf(opened));

  /// 很舊的資料沒有修改時間，不送。
  num? _seen(T item) => version(item) > 0 ? version(item) : null;
}

/// 別處一直在改時，重讀幾次就停下來。
const _tries = 3;

bool _changed(Object error) => error is ApiException && error.statusCode == 409;

/// 修改一筆。[opened] 是使用者看到的那一版，和帳上不一樣就先問。
///
/// 送出前先讀一次，舊的伺服器不核對版本；讀完到送出之間又被改掉時，新的伺服器會回 409。
Future<PlanSaved> planUpdate<T>(
  PlanTable<T> table,
  T opened,
  Map<String, dynamic> body, {
  void Function(T latest)? onConflict,
}) async {
  final id = table.idOf(opened);
  late T now;
  for (var tries = 1; ; tries++) {
    final found = await table._find(id);
    if (found == null) return PlanSaved.gone;
    now = found;
    if (table.version(now) != table.version(opened) && table.same(now, body)) {
      return PlanSaved.saved;
    }
    if (!table._untouched(now, opened)) {
      onConflict?.call(now);
      return PlanSaved.conflict;
    }
    try {
      await table.put(id, {...body, 'expectedUpdatedAt': ?table._seen(now)});
      return PlanSaved.saved;
    } on ApiException catch (error) {
      if (error.statusCode == 404) return PlanSaved.gone;
      if (_changed(error) && tries < _tries) continue;
      if (!planUncertain(error)) rethrow;
    } catch (_) {
      // 沒收到可以用的回應，下面再確認。
    }
    break;
  }
  try {
    final after = await table._find(id);
    // 版本沒有變就是還沒寫進去，有些欄位（例如留空的手續費）光看內容看不出來。
    if (after != null &&
        table.version(after) != table.version(now) &&
        table.same(after, body)) {
      return PlanSaved.saved;
    }
  } catch (_) {
    // 還是連不上。
  }
  throw const PlanUnsure();
}

/// 刪除一筆。已經不在了也算刪好；[opened] 之後被改過就不刪，請使用者看過現在的內容。
Future<void> planDelete<T>(PlanTable<T> table, T opened) async {
  final id = table.idOf(opened);
  var now = opened;
  for (var tries = 1; ; tries++) {
    Object? problem;
    try {
      return await table.delete(id, expectedUpdatedAt: table._seen(now));
    } on ApiException catch (error) {
      if (error.statusCode == 404) return;
      if (!planUncertain(error) && !_changed(error)) rethrow;
      problem = error;
    } catch (error) {
      problem = error;
    }
    final T? found;
    try {
      found = await table._find(id);
    } catch (_) {
      throw const PlanUnsure();
    }
    if (found == null) return;
    if (!_changed(problem)) throw const PlanUnsure();
    if (!table._untouched(found, opened) || tries >= _tries) {
      throw AddRefusal(trKey('uiAppPlanDeleteChanged'));
    }
    now = found;
  }
}
