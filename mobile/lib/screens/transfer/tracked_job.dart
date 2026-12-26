import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api/transfer_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_changes.dart';
import '../../offline/connectivity_service.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../add/plain_error.dart';
import '../plan/plan_save.dart' show planUncertain;

enum JobPhase {
  idle,
  sending,

  /// 沒收到回應，正在問伺服器這一次到底有沒有做完。
  checking,
  done,

  /// 確定沒有做。
  failed,

  /// 問過了，還是不知道。
  unknown,
}

/// 送出去的是什麼。App 關掉以後也留在手機裡，下次打開才查得到結果，所以不含帳目內容。
abstract class JobOrder {
  const JobOrder({
    required this.action,
    required this.name,
    required this.ledgerId,
  });

  /// 伺服器的操作紀錄裡叫什麼。
  final String action;

  /// 檔名。
  final String name;
  final String ledgerId;

  /// 這筆紀錄說的是不是這一次。
  bool matches(OperationRecord record);

  Map<String, dynamic> toJson();
}

/// 一次會寫入很多資料、要做好幾分鐘的工作：匯入、從資料包補回。
///
/// 整個 App 共用一份，離開頁面再回來還看得到。送出前先記下伺服器已經有哪些操作紀錄，
/// 沒收到回應時看有沒有多一筆，才能說出真正的結果，不會叫人再送一次。
abstract class TrackedJob<O extends JobOrder, R> extends ChangeNotifier
    with WidgetsBindingObserver {
  TrackedJob(this._key);

  final String _key;
  final api = ApiClient.instance;

  JobPhase phase = JobPhase.idle;
  O? order;
  R? result;

  /// 沒有做成的原因。
  String message = '';

  /// 結果是從操作紀錄查到的，只有筆數。
  bool fromLog = false;

  Set<String>? _before;
  int _run = 0, _login = 0;
  bool _away = false;

  bool get busy => phase == JobPhase.sending || phase == JobPhase.checking;
  bool get canCheckAgain => phase == JobPhase.unknown && _before != null;

  O orderFrom(Map<String, dynamic> json);

  /// 伺服器是不是還在做。null 是這種工作查不到。
  Future<bool?> stillRunning(O order);

  /// 伺服器記下的筆數。
  R resultFrom(OperationRecord record);

  /// 伺服器記下「沒有做成」、「沒有收到」和「不確定」時說的話。
  String get failedText;
  String get missingText;
  String get unsureText;

  /// 伺服器拒絕的說法。沒有特別要改的就回傳 null。
  String? refusal(ApiException error) => null;

  /// 斷線時檔案還沒傳完，伺服器一定沒有做。說得準才回傳原因。
  String? get cutShort => null;

  /// 伺服器查不到進度的工作，問幾次還沒有紀錄就先說不確定。
  int get patience => 20;

  /// 有了結果，或問不出結果。
  @protected
  void ended() {}

  bool _current(int run) =>
      run == _run && api.isLoggedIn && _login == api.loginCount;

  /// 等的時候已經有結果，或登出、換了人。換了人就整個收起來，手機裡的紀錄留著，
  /// 同一個人再登入時還查得到。
  bool _stale(int run) {
    if (_current(run)) return false;
    if (run == _run) clear();
    return true;
  }

  void _set(JobPhase next, {String text = ''}) {
    phase = next;
    message = text;
    notifyListeners();
  }

  /// 換了人就不能再顯示上一個人的。
  void dropOthers() {
    if (phase != JobPhase.idle && !_current(_run)) clear();
  }

  void clear() {
    _run++;
    _watch(false);
    order = null;
    result = null;
    _before = null;
    fromLog = false;
    _set(JobPhase.idle);
  }

  void _watch(bool on) {
    final online = ConnectivityService.instance.isOnline;
    online.removeListener(_onConnectivity);
    WidgetsBinding.instance.removeObserver(this);
    if (!on) return;
    online.addListener(_onConnectivity);
    WidgetsBinding.instance.addObserver(this);
  }

  void _onConnectivity() {
    if (ConnectivityService.instance.online) checkAgain();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _away = true;
    if (state != AppLifecycleState.resumed || !_away) return;
    _away = false;
    if (phase == JobPhase.sending) unawaited(_peek(_run));
    checkAgain();
  }

  /// 送出。[send] 回傳結果，看不懂回應時丟 [FormatException]。
  Future<void> start(
    O order, {
    required String? user,
    required Future<R> Function() send,
  }) async {
    if (busy) return;
    final run = ++_run;
    _login = api.loginCount;
    this.order = order;
    result = null;
    fromLog = false;
    _before = null;
    _set(JobPhase.sending);
    try {
      _before = {for (final r in await api.myOperations(order.action)) r.id};
    } catch (error) {
      if (_stale(run)) return;
      if (planUncertain(error)) {
        return _set(JobPhase.failed, text: trKey('uiAppTransferNotSent'));
      }
      // 舊的伺服器沒有這份紀錄，照樣可以送，只是之後查不到。
    }
    if (_stale(run)) return;
    _watch(true);
    if (user != null) await _remember(user);
    if (_stale(run)) return;
    try {
      final reply = await api.inLedger(order.ledgerId, send);
      if (_stale(run)) return;
      _finish(reply);
    } catch (error) {
      if (_stale(run)) return;
      final reason = _refused(error) ?? cutShort;
      if (reason == null) return _check(run);
      _over(JobPhase.failed, text: reason);
    }
  }

  /// 確定沒有做時的原因，不確定時是 null。
  String? _refused(Object error) {
    if (error is! ApiException) return null;
    // 自己的伺服器說失敗時會附說明，那是整批還原了。逾時或中間的機器回的錯誤，
    // 伺服器可能還在做。
    final explained =
        error.statusCode >= 500 &&
        !const {502, 504}.contains(error.statusCode) &&
        (error.code.isNotEmpty || !error.message.contains('HTTP'));
    if (explained) return failedText;
    if (planUncertain(error)) return null;
    return refusal(error) ?? plainError(error);
  }

  void _finish(R reply) {
    result = reply;
    _over(JobPhase.done);
  }

  void _over(JobPhase next, {String text = ''}) {
    _run++;
    _login = api.loginCount;
    _watch(false);
    unawaited(_forget());
    _set(next, text: text);
    // 沒收到回應時已經通知過一次，那時可能還沒寫完，所以有結果時再通知。
    ledgerChanges.value++;
    ended();
  }

  void _settle(OperationRecord record) {
    if (record.success) {
      fromLog = true;
      _finish(resultFrom(record));
    } else {
      _over(JobPhase.failed, text: failedText);
    }
  }

  /// 問不出結果，之後還可以再查。
  void _unsure() {
    _set(JobPhase.unknown, text: unsureText);
    ledgerChanges.value++;
    ended();
  }

  Future<OperationRecord?> _find() async {
    final order = this.order!, before = _before!;
    final records = await api.myOperations(order.action);
    return records
        .where(
          (record) =>
              !before.contains(record.id) &&
              isSameLedger(record.ledgerId, order.ledgerId) &&
              order.matches(record),
        )
        .lastOrNull;
  }

  /// App 從背景回來時，原本的連線可能已經斷了卻沒有通知。一邊等一邊查。
  Future<void> _peek(int run) async {
    while (_before != null) {
      await Future<void>.delayed(const Duration(seconds: 4));
      if (_stale(run) || phase != JobPhase.sending) return;
      try {
        final record = await _find();
        if (_stale(run) || phase != JobPhase.sending) return;
        if (record != null) return _settle(record);
      } catch (_) {
        // 等一下再查。
      }
    }
  }

  void checkAgain() {
    if (canCheckAgain && _current(_run)) unawaited(_check(_run));
  }

  Future<void> _check(int run) async {
    final order = this.order!;
    if (_before == null) return _unsure();
    _set(JobPhase.checking);
    final waited = Stopwatch()..start();
    // 連續幾次都說沒有在做，也沒有紀錄。
    var quiet = 0;
    for (var turn = 0; turn < 60; turn++) {
      if (turn > 0) {
        await Future<void>.delayed(Duration(seconds: turn < 5 ? 2 : 5));
        if (_stale(run)) return;
      }
      try {
        // 先問有沒有在做再找紀錄：剛好這時做完的話，紀錄已經在了。
        final running = await api.inLedger(
          order.ledgerId,
          () => stillRunning(order),
        );
        final record = await _find();
        if (_stale(run)) return;
        if (record != null) return _settle(record);
        quiet = running == false ? quiet + 1 : 0;
        if (quiet >= 4) return _over(JobPhase.failed, text: missingText);
        if (running == null && turn >= patience) break;
      } catch (_) {
        if (_stale(run)) return;
      }
      if (waited.elapsed > const Duration(minutes: 6)) break;
    }
    _unsure();
  }

  Future<void> _remember(String user) async {
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setString(
        _key,
        jsonEncode({
          ...order!.toJson(),
          'user': user,
          'before': [...?_before],
        }),
      );
    } catch (_) {
      // 記不住時只是 App 關掉後查不到，不影響這一次。
    }
  }

  Future<void> _forget() async {
    try {
      await (await SharedPreferences.getInstance()).remove(_key);
    } catch (_) {
      // 下次打開會再查一次，結果一樣。
    }
  }

  /// 上次送出後 App 就關掉了：接著查那一次的結果。
  Future<void> resume(String user) async {
    if (phase != JobPhase.idle) return;
    final Map<String, dynamic> json;
    try {
      final text = (await SharedPreferences.getInstance()).getString(_key);
      if (text == null) return;
      json = jsonDecode(text) as Map<String, dynamic>;
      if (json['user'] != user) return await _forget();
      if (phase != JobPhase.idle) return;
      order = orderFrom(json);
    } catch (_) {
      return _forget();
    }
    _before = {for (final id in json['before'] as List) '$id'};
    _login = api.loginCount;
    _watch(true);
    await _check(++_run);
  }
}
