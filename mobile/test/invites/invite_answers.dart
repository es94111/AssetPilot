// 帳本邀請的假伺服器：收到的邀請、連結預覽、加入、拒絕。照 server/internal/ledger/received.go。
import 'dart:convert';

import 'package:assetpilot/ledger_clock.dart';
import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

/// 信裡連結的權杖。
final mailToken = 'a' * 64;

int _from(Duration time) => LedgerClock.nowMs + time.inMilliseconds;

/// 寄給我、還沒回覆的一份。[left] 是還有多久到期。
Json inviteRow({
  String id = 'inv1',
  String ledger = '我們家',
  String inviter = '小華',
  String email = 'hua@example.com',
  String role = 'editor',
  Duration left = const Duration(days: 6),
}) => {
  'id': id,
  'ledgerName': ledger,
  'inviterName': inviter,
  'inviterEmail': email,
  'role': role,
  'createdAt': _from(left - const Duration(days: 7)),
  'expiresAt': _from(left),
};

/// 最近加入我的帳本的人。
Json joinRow({
  String ledgerId = 'home',
  String ledger = '我們家',
  String name = '小美',
  String email = 'mei@example.com',
  Duration ago = const Duration(hours: 2),
}) => {
  'ledgerId': ledgerId,
  'ledgerName': ledger,
  'name': name,
  'email': email,
  'joinedAt': _from(-ago),
};

/// 用受邀的信箱登入時，看得到連結的全部內容。
Json linkOf(Json row, {String state = 'pending', String? ledgerId}) => {
  ...row,
  'state': state,
  'mine': true,
  'emailHint': 'de•••@example.com',
  'canRegister': true,
  'ledgerId': ?ledgerId,
};

/// 沒登入，或登入了別的帳號：只說是哪個信箱，不說是誰、哪一本。
Json maskedLink({
  String hint = 'hu•••@example.com',
  bool canRegister = false,
}) => {
  'state': 'pending',
  'mine': false,
  'emailHint': hint,
  'canRegister': canRegister,
  'expiresAt': _from(const Duration(days: 6)),
};

http.Response _reply(Object? body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final _invalid = _reply({'error': '邀請連結無效或已失效'}, 404);

mixin InviteAnswers {
  /// 寄給我、等著回覆的，新的在前。
  List<Json> invites = [];
  int unverified = 0;
  List<Json> joins = [];

  /// 連結的權杖指的是哪一份，見 [linkOf] 與 [maskedLink]。不在這裡的回 404。
  final links = <String, Json>{};

  /// 伺服器還是舊的：不認得列出、預覽和拒絕，回的是網頁，不是 JSON。
  bool oldInvites = false;

  /// 加入以後，帳本清單多一本。
  void addLedger(Json ledger) {}

  http.Response? answerInvite(http.Request request) {
    const base = '/api/ledgers/invitations';
    final path = request.url.path;
    if (!path.startsWith(base)) return null;
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    final step = '${request.method} ${path.substring(base.length)}';
    if (oldInvites && step != 'POST /accept') {
      return http.Response(
        request.method == 'GET' ? 'Not Found' : 'Method Not Allowed',
        request.method == 'GET' ? 404 : 405,
      );
    }
    final link = links[body['token']];
    if (step == 'GET ') {
      return _reply({
        'invitations': invites,
        'unverified': unverified,
        'joined': joins,
      });
    }
    if (step == 'POST /preview') return link == null ? _invalid : _reply(link);
    final row = body['invitationId'] == null
        ? link
        : invites.where((row) => row['id'] == body['invitationId']).firstOrNull;
    if (row == null) return _invalid;
    if (row['mine'] == false) {
      return _reply({'error': '請使用收到邀請的電子郵件帳號登入'}, 403);
    }
    if (!const {null, 'pending', 'accepted'}.contains(row['state'])) {
      return _invalid;
    }
    invites = [...invites]..removeWhere((other) => other['id'] == row['id']);
    if (body['token'] != null) unverified = 0; // 權杖能證明信箱是本人的
    if (step == 'POST /decline') return _reply({'ok': true});
    final ledgerId = 'joined-${row['id']}';
    if (link != null) {
      links['${body['token']}'] = linkOf(
        link,
        state: 'accepted',
        ledgerId: ledgerId,
      );
    }
    addLedger({
      'id': ledgerId,
      'name': row['ledgerName'],
      'isShared': true,
      'isPersonal': false,
      'role': row['role'],
      'memberCount': 2,
    });
    return _reply({
      'ledgerId': ledgerId,
      if (!oldInvites) 'ledgerName': row['ledgerName'],
      'role': row['role'],
      'accepted': true,
    });
  }
}
