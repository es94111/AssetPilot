import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../api/backup_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../settings/settings_notice.dart' show NoticeKind;

/// 還原或上傳的結果。[signIn] 是網站已經換成別的內容，要重新登入才能繼續用。
typedef BackupOutcome = ({NoticeKind kind, String text, bool signIn});

/// 送出過、還不知道結果的那一次。
typedef _Pending = ({String userId, DateTime since});

/// 知道結果以前記住送出過一次還原或上傳。
///
/// 沒收到回應、離開這一頁、App 被系統關掉都不會忘記，回來時用伺服器的操作紀錄查出
/// 真正的結果。只記是誰、什麼時候送出，不記密語和檔名。
class BackupWatch extends ChangeNotifier {
  BackupWatch._(
    this._place,
    this._actions,
    this._read, {
    required this.patience,
    required this.gaveUp,
  });

  /// 伺服器收到還原後，每一種結果都會寫紀錄，傳到一半斷線也會。真的在還原時其他請求
  /// 會被擋下來，所以能正常回答、又一直沒有紀錄，就是沒有開始。
  static final restore = BackupWatch._(
    'assetpilot.siteBackup.restore',
    const ['restore_backup', 'restore_failed'],
    _readRestore,
    patience: const Duration(minutes: 5),
    gaveUp: () => trKey('uiAppBackupNoTrace'),
  );

  static final cloud = BackupWatch._(
    'assetpilot.siteBackup.cloud',
    const ['mega_s4_backup'],
    _readCloud,
    // 上傳時伺服器照常回答，看不出來還在不在做，所以等久一點。
    patience: const Duration(minutes: 40),
    gaveUp: () => trKey('uiTransferMegaUnsure'),
  );

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  final String _place;
  final List<String> _actions;
  final BackupOutcome Function(BackupRecord record, bool sameLogin) _read;

  /// 伺服器正常回答卻沒有紀錄，過了多久就不再等。
  final Duration patience;

  /// 不再等的時候說的話。
  final String Function() gaveUp;

  _Pending? _pending;
  int _login = 0;
  bool _loaded = false;
  bool _sameLogin = false;
  bool _checking = false;
  DateTime? _quietSince;

  /// 還在送出，結果由送出的那一頁說。
  bool sending = false;

  /// 伺服器暫停服務，還原時就是這樣。
  bool paused = false;
  bool unreachable = false;
  BackupOutcome? outcome;

  /// 已經有一張卡片在請人重新登入。
  bool asking = false;

  /// 送出過，還不知道結果。
  bool get waiting => _pending != null && !sending;
  bool get busy => _pending != null;

  @visibleForTesting
  void reset() {
    _loaded = sending = paused = unreachable = _checking = asking = false;
    _pending = null;
    _quietSince = null;
    outcome = null;
  }

  /// 送出以前記下來。讀不到伺服器時間時丟出錯誤，這時什麼都還沒有送出。
  Future<void> begin() async {
    final api = ApiClient.instance;
    final (me, now) = await (api.me(), api.serverNow()).wait;
    final pending = (userId: '${me['id']}', since: now);
    final store = await SharedPreferences.getInstance();
    await store.setString(
      _place,
      jsonEncode({
        'userId': pending.userId,
        'since': now.millisecondsSinceEpoch,
      }),
    );
    _pending = pending;
    _login = api.loginCount;
    _loaded = _sameLogin = sending = true;
    paused = unreachable = false;
    _quietSince = null;
    outcome = null;
    notifyListeners();
  }

  /// 沒收到回應，之後向伺服器查。
  void lost() {
    sending = false;
    notifyListeners();
  }

  /// 知道結果了。確定沒有開始、原因寫在表單上時不用給 [result]。
  Future<void> finish([BackupOutcome? result]) async {
    _pending = null;
    sending = paused = unreachable = false;
    outcome = result;
    notifyListeners();
    await (await SharedPreferences.getInstance()).remove(_place);
  }

  /// 還原以前的副本放在哪裡。失敗的回應沒有說時，從操作紀錄找。
  Future<Object?> snapshot() async {
    final pending = _pending;
    if (pending == null) return null;
    try {
      final record = await _record(pending);
      return record?.about['before_restore_path'];
    } catch (_) {
      return null; // 找不到時照樣說失敗的原因。
    }
  }

  Future<BackupRecord?> _record(_Pending pending) => ApiClient.instance
      .backupRecord(_actions, userId: pending.userId, since: pending.since);

  void dismiss() {
    if (outcome == null) return;
    outcome = null;
    notifyListeners();
  }

  /// 查一次。登入失效時回傳 false，記著的那一次留到重新登入後再查。
  Future<bool> check() async {
    if (_checking) return true;
    _checking = true;
    try {
      await _load();
      final pending = _pending;
      if (pending == null || sending) return true;
      final record = await _record(pending);
      if (_pending != pending) return true;
      paused = unreachable = false;
      if (record != null) {
        await finish(_read(record, _sameLogin));
        return true;
      }
      final quiet = _quietSince ??= clock();
      if (clock().difference(quiet) >= patience) {
        await finish((kind: NoticeKind.warn, text: gaveUp(), signIn: false));
      }
    } on ApiException catch (error) {
      if (error.statusCode == 401) return false;
      paused = error.statusCode == 503;
      unreachable = !paused;
      _quietSince = null;
    } catch (_) {
      unreachable = true;
      _quietSince = null;
    } finally {
      _checking = false;
      notifyListeners();
    }
    return true;
  }

  /// 換人或重新登入後，只留下存在手機上、屬於這個人的那一次。
  Future<void> _load() async {
    final api = ApiClient.instance;
    if (_loaded && _login == api.loginCount) return;
    if (_login != api.loginCount) {
      outcome = null;
      sending = false;
    }
    _pending = null;
    _sameLogin = false;
    final login = api.loginCount;
    final store = await SharedPreferences.getInstance();
    final text = store.getString(_place);
    if (text != null) {
      final saved = jsonDecode(text) as Map<String, dynamic>;
      if ('${(await api.me())['id']}' == saved['userId']) {
        _pending = (
          userId: '${saved['userId']}',
          since: DateTime.fromMillisecondsSinceEpoch(
            saved['since'] as int,
            isUtc: true,
          ),
        );
      }
    }
    _login = login;
    _loaded = true;
  }
}

/// 副本在伺服器的哪裡，要換回去時用得到。
String snapshotWords(Object? path) => path is String && path.isNotEmpty
    ? trKey('featuresDataTransferDatabaseSnapshotLocation', {'path': path})
    : '';

BackupOutcome restoreDone(Object? path, {required bool signIn}) => (
  kind: NoticeKind.good,
  text: [
    trKey(signIn ? 'uiTransferRestoreDone' : 'uiAppBackupDone'),
    '${trKey('uiTransferRestoreDoneHint')}${snapshotWords(path)}',
  ].join('\n'),
  signIn: signIn,
);

BackupOutcome restoreFailed(String reason, [Object? path]) => (
  kind: NoticeKind.bad,
  text: '${trKey('uiTransferRestoreFailed')}\n$reason${snapshotWords(path)}',
  signIn: false,
);

BackupOutcome _readRestore(BackupRecord record, bool sameLogin) {
  final about = record.about;
  final path = about['before_restore_path'];
  if (record.action == 'restore_backup') {
    return restoreDone(path, signIn: sameLogin);
  }
  return restoreFailed(switch ((
    about['failure_stage'],
    about['failure_reason'],
  )) {
    ('rollback_postgres_sql', _) => trKey('uiAppBackupStuck'),
    ('restore_postgres_sql', _) => trKey('uiAppBackupUndone'),
    (_, 'incomplete_upload') => trKey('uiTransferRestoreIncomplete'),
    (_, 'decryption_failed') => trKey('uiAppBackupWrongPhrase'),
    _ => trKey('uiAppBackupRefused'),
  }, path);
}

BackupOutcome _readCloud(BackupRecord record, bool _) =>
    record.result == 'success'
    ? cloudDone(record.about['bucket'], record.about['object_key'])
    : (
        kind: NoticeKind.bad,
        text: trKey('featuresDataTransferMessagesMegaBackupFailed'),
        signIn: false,
      );

BackupOutcome cloudDone(Object? bucket, Object? key) => (
  kind: NoticeKind.good,
  text: trKey('featuresDataTransferMessagesUploadedTo', {
    'bucket': bucket ?? '',
    'key': key ?? '',
  }),
  signIn: false,
);
