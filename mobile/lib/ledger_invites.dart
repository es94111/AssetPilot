import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'l10n.dart';
import 'ledger_clock.dart';

/// 名稱是別人自己取的。換行和會改變文字方向的字元拿掉，才不會排成像 App 說的話。
String _plain(Object? text) => '${text ?? ''}'
    .replaceAll(RegExp('[\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

List<Map<String, dynamic>> _rows(Object? list) => [
  for (final row in list as List? ?? const [])
    (row as Map).cast<String, dynamic>(),
];

/// 一份還沒回覆的帳本邀請。加入以前伺服器只給這些，沒有帳本的識別碼、成員和金額。
class LedgerInvite {
  /// 有 [token] 的是從信裡的連結打開的。
  LedgerInvite.fromJson(Map<String, dynamic> json, {this.token = ''})
    : id = '${json['id'] ?? ''}',
      ledgerName = _plain(json['ledgerName']),
      inviterName = _plain(json['inviterName']),
      inviterEmail = _plain(json['inviterEmail']),
      role = '${json['role'] ?? 'viewer'}',
      expiresAt = (json['expiresAt'] as num? ?? 0).toInt();

  /// 伺服器比 App 舊，只知道連結裡有一份邀請。
  LedgerInvite.unread(this.token)
    : id = '',
      ledgerName = '',
      inviterName = '',
      inviterEmail = '',
      role = '',
      expiresAt = 0;

  final String id, token, ledgerName, inviterName, inviterEmail, role;
  final int expiresAt;

  /// 哪一次登入看到的。
  final _login = ApiClient.instance.loginCount;

  /// 知道是誰、哪一本。
  bool get known => id.isNotEmpty;

  /// 沒有取名字的人寫信箱。
  String get inviter => inviterName.isEmpty ? inviterEmail : inviterName;

  bool get readOnly => role == 'viewer';

  /// 回覆時怎麼說是哪一份。權杖只寄到受邀的信箱，送它可以順便證明信箱是本人的。
  Map<String, String> get _which =>
      token.isEmpty ? {'invitationId': id} : {'token': token};
}

/// 最近有人加入我的帳本。
class LedgerJoin {
  LedgerJoin.fromJson(Map<String, dynamic> json)
    : ledgerId = '${json['ledgerId'] ?? ''}',
      ledgerName = _plain(json['ledgerName']),
      name = _plain(json['name']),
      email = _plain(json['email']),
      joinedAt = (json['joinedAt'] as num? ?? 0).toInt();

  final String ledgerId, ledgerName, name, email;
  final int joinedAt;

  String get who => name.isEmpty ? email : name;

  String get _key => '$ledgerId@$joinedAt';
}

/// 剛加入的帳本。
typedef JoinedLedger = ({String id, String name, bool readOnly});

/// 帳本邀請：別人寄給我、還沒回覆的，以及最近加入我的帳本的人。
///
/// 整個 App 共用一份 `GET /api/ledgers/invitations`，首頁的卡片、待處理、鈴鐺、切換帳本
/// 和「帳本與成員」都讀這裡。內容只給讀它的那一次登入看，換了人不會看到上一個人的。
///
/// 「晚點再說」和「有人加入」看過了沒有，只記在這台手機。
class LedgerInvites extends ChangeNotifier {
  LedgerInvites._();

  static final LedgerInvites instance = LedgerInvites._();

  static const _marksKey = 'ledgerInvites.marks';

  /// 換頁或切回 App 時，距離上次這麼久才重讀。
  static const _fresh = Duration(minutes: 1);

  /// 剩不到一天時再展開一次。
  static const _soon = Duration(days: 1);

  /// 邀請七天到期，有人加入也只提七天，再久的紀錄用不到了。
  static const _keepMarks = Duration(days: 30);

  final _api = ApiClient.instance;

  /// 下面的內容屬於哪一次登入，-1 是還沒讀到。
  int _login = -1;
  List<LedgerInvite> _invites = const [];
  List<LedgerJoin> _joins = const [];
  int _unverified = 0;
  bool _failed = false;

  /// 按了加入，還沒有結果的那一份。沒收到回應時可能已經加入，清單裡就沒有了，
  /// 要留著讓人再按一次才知道。
  LedgerInvite? _held;

  int _request = 0;
  Future<void>? _loading;
  int? _askedAt;
  int _askedBy = -1;

  /// 什麼時候按了「晚點再說」，或看過誰加入。
  Map<String, int> _marks = {};

  /// 看過誰加入，但首頁那一行還留著，離開首頁才收起來。
  final _kept = <String>{};

  /// 到期或剩不到一天時，畫面要自己換。
  Timer? _timer;

  /// 這次登入讀到過了。
  bool get loaded => _login == _api.loginCount;

  /// 還沒讀到過，而且最近一次沒有成功。
  bool get failed => _failed && !loaded;

  /// 還沒回覆也還沒到期的，新的在前。
  List<LedgerInvite> get open => [
    if (loaded)
      for (final invite in _invites)
        if (invite.expiresAt > LedgerClock.nowMs || invite.id == _held?.id)
          invite,
  ];

  /// 有幾份邀請寄到這個信箱，但還沒證明信箱是本人的，所以看不到內容。
  int get unverified => loaded ? _unverified : 0;

  /// 等著回覆的總共幾份，鈴鐺的數字用。
  int get count => open.length + unverified;

  /// 要展開的那一份：最新的、還沒收起來的。剛收到時收起來過的，剩不到一天時再展開一次。
  LedgerInvite? get expanded => open.where((i) => !_putOff(i)).firstOrNull;

  /// 看不到內容的那幾份要不要展開說明。
  bool get expandsUnverified =>
      expanded == null && unverified > 0 && !_marks.containsKey(_unverifiedKey);

  /// 首頁正展開著一張邀請，「待處理」就不用再列一次。
  bool get showing =>
      welcome == null && (expanded != null || expandsUnverified);

  /// 還沒看過的「有人加入」，和這次在首頁看過、還沒離開的。
  List<LedgerJoin> get joins => [
    if (loaded)
      for (final join in _joins)
        if (_kept.contains(join._key) || !_marks.containsKey(join._key)) join,
  ];

  /// 快到期了。
  bool endsSoon(LedgerInvite invite) => LedgerClock.nowMs >= _lastDay(invite);

  int _lastDay(LedgerInvite invite) => invite.expiresAt - _soon.inMilliseconds;

  bool _putOff(LedgerInvite invite) => switch (_marks[invite.id]) {
    null => false,
    final at => at >= _lastDay(invite) || !endsSoon(invite),
  };

  /// 看不到是哪幾份，用份數當名字：多一份就再提醒一次。
  String get _unverifiedKey => '$_unverifiedMark$unverified';
  static const _unverifiedMark = 'unverified:';

  // ── 讀取 ──────────────────────────────────────────────────

  /// 重讀。不到一分鐘前才問過就不問，[force] 是使用者自己要求的，例如下拉。
  /// 讀不到時留著原本的內容，也不打擾使用者。
  Future<void> refresh({bool force = false}) {
    if (_askedBy == _api.loginCount) {
      if (_loading case final loading?) return loading;
      final waited = LedgerClock.nowMs - (_askedAt ?? 0);
      if (!force && waited < _fresh.inMilliseconds) return Future.value();
    }
    late final Future<void> loading;
    loading = _load().whenComplete(() {
      if (identical(_loading, loading)) _loading = null;
    });
    return _loading = loading;
  }

  Future<void> _load() async {
    final request = ++_request, login = _api.loginCount;
    _askedAt = LedgerClock.nowMs;
    _askedBy = login;
    // 等的時候可能回覆了其中一份、登出或換了人。
    bool stale() => request != _request || login != _api.loginCount;
    try {
      final reply = await _api.receivedLedgerInvitations();
      final preferences = await SharedPreferences.getInstance();
      if (stale()) return;
      final invites = [
        for (final row in _rows(reply['invitations']))
          LedgerInvite.fromJson(row),
      ];
      if (_held case final held?) {
        invites
          ..removeWhere((invite) => invite.id == held.id)
          ..insert(0, held);
      }
      _joins = [
        for (final row in _rows(reply['joined'])) LedgerJoin.fromJson(row),
      ];
      _invites = invites;
      _unverified = (reply['unverified'] as num? ?? 0).toInt();
      _marks = {..._savedMarks(preferences), ..._marks};
      _login = login;
      _failed = false;
    } catch (_) {
      if (stale()) return;
      _failed = true;
    }
    _changed();
  }

  /// 登出時呼叫。手機裡的紀錄留著，同一個人登入回來不會又展開一次；只有份數的那一項
  /// 分不出是誰的，要拿掉。
  void clear() {
    if (_marks.keys.any((key) => key.startsWith(_unverifiedMark))) {
      unawaited(_saveMarks(const {}, leaving: true));
    }
    _request++;
    _loading = null;
    _askedBy = _login = -1;
    _invites = const [];
    _joins = const [];
    _unverified = 0;
    _failed = false;
    _held = null;
    _welcome = null;
    _marks = {};
    _kept.clear();
    _changed();
  }

  // ── 回覆 ──────────────────────────────────────────────────

  /// 加入。已經加入時也會成功，所以沒收到回應時再按一次就好。
  Future<JoinedLedger> accept(LedgerInvite invite) async {
    final reply = await _api.acceptLedgerInvitation(invite._which);
    final id = reply['ledgerId'];
    if (id is! String || id.isEmpty) throw const FormatException('ledgerId');
    var name = _plain(reply['ledgerName']);
    if (name.isEmpty) name = await _nameOf(id); // 比較舊的伺服器不會說
    if (name.isEmpty) name = trKey('uiAppLedgerShared');
    _forget(invite);
    return (id: id, name: name, readOnly: reply['role'] == 'viewer');
  }

  Future<String> _nameOf(String ledgerId) async {
    try {
      for (final row in (await _api.ledgers()).whereType<Map>()) {
        if (row['id'] == ledgerId) return _plain(row['name']);
      }
    } catch (_) {
      // 只是少了名稱。
    }
    return '';
  }

  /// 拒絕。早就被收回或過期的也算完成，反正不會再出現。
  Future<void> decline(LedgerInvite invite) async {
    try {
      await _api.declineLedgerInvitation(invite._which);
    } on ApiException catch (error) {
      if (error.statusCode != 404 || error.serverOld) rethrow;
    }
    drop(invite);
  }

  /// 這一份已經不能用了。
  void drop(LedgerInvite invite) {
    _forget(invite);
    unawaited(refresh(force: true));
  }

  /// 沒收到回應，或還沒看完不能加入的原因，先留著。
  ///
  /// 等到斷線時可能已經登出，那是上一個人的邀請，不能留給下一個人。
  void hold(LedgerInvite invite) {
    if (invite.known && invite._login == _api.loginCount) _held = invite;
  }

  void _forget(LedgerInvite invite) {
    if (_held?.id == invite.id) _held = null;
    _invites = [
      for (final other in _invites)
        if (other.id != invite.id) other,
    ];
    // 還在路上的是回覆以前的清單。
    _request++;
    _loading = null;
    _changed();
  }

  // ── 這台手機記得的 ────────────────────────────────────────

  /// 晚點再說：首頁的卡片收成「待處理」的一列。[shown] 是正在看的那一份。
  ///
  /// 卡片上寫了還有幾份，所以一起收，不會關一張又跳一張；剩不到一天的那幾份
  /// 還是會各自再展開一次。
  void later([LedgerInvite? shown]) => _mark([
    ?shown?.id,
    for (final invite in open)
      if (invite.id != shown?.id && !endsSoon(invite)) invite.id,
    if (unverified > 0) _unverifiedKey,
  ]);

  /// 首頁那一行看過了。這次先留著，下次回到首頁才不見。
  void sawJoins() {
    final keys = [for (final join in joins) join._key];
    _kept.addAll(keys);
    _mark(keys);
  }

  /// 收起誰加入的那一行。給了 [ledgerId] 就只收那一本的，例如剛看過它的成員。
  void closeJoins([String? ledgerId]) {
    final keys = [
      for (final join in joins)
        if (ledgerId == null || join.ledgerId == ledgerId) join._key,
    ];
    _kept.removeAll(keys);
    _mark(keys);
  }

  /// 離開首頁了，看過的那一行收起來。
  void dropSeenJoins() {
    if (_kept.isEmpty) return;
    _kept.clear();
    _changed();
  }

  void _mark(List<String> keys) {
    if (keys.isEmpty) return;
    final now = LedgerClock.nowMs;
    final marks = {for (final key in keys) key: now};
    _marks = {..._marks, ...marks};
    _changed();
    unawaited(_saveMarks(marks));
  }

  /// 併進手機裡原本的，舊的順便清掉。[leaving] 是正在登出。
  ///
  /// 讀和寫之間不能等：連按兩次時，後寫的會蓋掉前一次的。
  static Future<void> _saveMarks(
    Map<String, int> marks, {
    bool leaving = false,
  }) async {
    final oldest = LedgerClock.nowMs - _keepMarks.inMilliseconds;
    try {
      final preferences = await SharedPreferences.getInstance();
      final all = {..._savedMarks(preferences), ...marks}
        ..removeWhere(
          (key, at) =>
              at < oldest || leaving && key.startsWith(_unverifiedMark),
        );
      await preferences.setString(_marksKey, jsonEncode(all));
    } catch (_) {
      // 存不了只是下次會再展開一次。
    }
  }

  static Map<String, int> _savedMarks(SharedPreferences preferences) {
    try {
      final saved = jsonDecode(preferences.getString(_marksKey) ?? '{}');
      return Map.of((saved as Map).cast<String, int>());
    } catch (_) {
      return const {}; // 看不懂的就當成什麼都沒記
    }
  }

  // ── 加入以後 ──────────────────────────────────────────────

  JoinedLedger? _welcome;

  /// 剛加入、還沒看過說明的那一本。只有正在看它的首頁時才有。
  JoinedLedger? get welcome =>
      _welcome?.id == _api.activeLedgerId ? _welcome : null;

  void closeWelcome() {
    if (_welcome == null) return;
    _welcome = null;
    _changed();
  }

  /// 正在換到剛加入的那一本。
  bool get entering => _entering;
  bool _entering = false;

  /// 換過去了，主畫面要回到首頁。
  ValueListenable<int> get entered => _entered;
  final _entered = ValueNotifier(0);

  /// 換到 [ledger]，回到它的首頁。[welcome] 是剛加入，首頁最上面說明一次。
  Future<void> enter(JoinedLedger ledger, {bool welcome = true}) async {
    _welcome = welcome ? ledger : null;
    _entering = true;
    try {
      await _api.setActiveLedgerId(ledger.id, readOnly: ledger.readOnly);
    } finally {
      _entering = false;
    }
    _entered.value++;
    unawaited(refresh(force: true));
  }

  // ── 時間到了自己換 ────────────────────────────────────────

  void _changed() {
    _watch();
    notifyListeners();
  }

  /// 有人在看才計時，最後一個離開就取消。
  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (_timer == null) _watch();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _watch();
  }

  void _watch() {
    _timer?.cancel();
    _timer = null;
    if (!hasListeners || !loaded) return;
    final now = LedgerClock.nowMs;
    int? next;
    for (final invite in _invites) {
      for (final at in [_lastDay(invite), invite.expiresAt]) {
        if (at > now && (next == null || at < next)) next = at;
      }
    }
    if (next == null) return;
    _timer = Timer(Duration(milliseconds: next - now), _changed);
  }
}
