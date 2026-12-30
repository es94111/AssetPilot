import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../ledger_invites.dart';
import '../../platform/invite_link.dart' show isInviteToken;
import 'invite_card.dart';
import 'invite_note.dart';
import 'invite_stack.dart';
import 'settings_feed.dart';

/// 「帳本與成員」最上面：從連結打開的那一份邀請，以及這個信箱收到的其他邀請。
///
/// 平常打開就列出全部，回覆以後才消失。從連結來的時候，先問伺服器這一份現在怎麼了：
/// 能加入就給按鈕，不能就說原因和下一步。
class InviteArea extends StatefulWidget {
  const InviteArea({
    super.key,
    this.token = '',
    this.asked = false,
    required this.onLinkDone,
    required this.onOpen,
  });

  /// 信裡的連結帶的權杖。
  final String token;

  /// 從擁有者自己傳的網址或「看邀請」來的。沒有邀請時要說明，不能什麼都不顯示。
  final bool asked;

  /// 連結處理完了：回覆了、收起來了，或看過原因了。
  final VoidCallback onLinkDone;
  final OpenLedger onOpen;

  @override
  State<InviteArea> createState() => _InviteAreaState();
}

class _InviteAreaState extends State<InviteArea> {
  final _invites = LedgerInvites.instance;
  late final _preview = Feed(
    () => ApiClient.instance.previewLedgerInvitation(widget.token),
  );

  /// 還在處理連結。
  late bool _link = widget.token.isNotEmpty || widget.asked;
  late final bool _whole = isInviteToken(widget.token);

  /// 打開這一頁以後重讀過了。之前讀到的可能沒有剛寄來的，不能馬上說沒有邀請。
  bool _checked = false;

  /// 在這裡按過「晚點再說」的，這次先收起來，下次打開時還在。還沒證明信箱的不知道
  /// 是哪一份，記成空字串。
  final _hidden = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_check());
    if (_whole) unawaited(_preview.load());
  }

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    await _invites.refresh(force: true);
    if (mounted) setState(() => _checked = true);
  }

  void _retry() {
    if (_whole) return unawaited(_preview.load());
    setState(() => _checked = false);
    unawaited(_check());
  }

  void _finishLink() {
    if (!_link) return;
    setState(() => _link = false);
    widget.onLinkDone();
  }

  void _answered(String id) {
    setState(() => _hidden.add(id));
    _finishLink();
  }

  Future<void> _open(JoinedLedger ledger, {required bool welcome}) {
    _finishLink();
    return widget.onOpen(ledger, welcome: welcome);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_invites, _preview]),
    builder: (context, _) => InviteStack(cards: _cards()),
  );

  List<Widget> _cards() {
    final linked = _linked();
    final reading = linked is InviteReading;
    final offered = linked is InviteCard ? linked.invite.id : '';
    final rows = [
      // 還沒讀到連結是清單裡的哪一份以前先不列，同一份才不會出現兩次。
      if (!reading)
        for (final invite in _invites.open)
          if (invite.id != offered && !_hidden.contains(invite.id)) invite,
    ];
    return [
      if (linked != null)
        KeyedSubtree(key: const ValueKey('invite-link'), child: linked),
      // 信裡的連結就能證明信箱是本人的，看得到那一份時不用再說一次。
      if (_invites.unverified > 0 &&
          !reading &&
          offered.isEmpty &&
          !_hidden.contains(''))
        UnverifiedInvite(
          key: const ValueKey('invite-unverified'),
          live: _link,
          canWait: _link,
          onDone: () => _answered(''),
        ),
      for (final (index, invite) in rows.indexed)
        InviteCard(
          key: ValueKey('invite-${invite.id}'),
          invite: invite,
          live: _link && linked == null && index == 0,
          canWait: _link && linked == null && index == 0,
          onDone: () => _answered(invite.id),
          onOpen: _open,
        ),
    ];
  }

  /// 連結要顯示的那一張。null 是沒有連結、處理完了，或邀請就在清單裡。
  Widget? _linked() {
    if (!_link) return null;
    if (widget.token.isEmpty) {
      if (_invites.count > 0) return null;
      if (!_checked) return const InviteReading();
      return _note(_invites.loaded ? InviteNote.none : InviteNote.unread);
    }
    if (!_whole) return _note(InviteNote.broken);
    if (_preview.data case final reply?) return _read(reply);
    return switch (_preview.error) {
      null => const InviteReading(),
      // 伺服器比 App 舊，還不能先看，照樣可以加入。
      ApiException(serverOld: true) => _offer(
        LedgerInvite.unread(widget.token),
      ),
      ApiException(statusCode: 404) => _note(InviteNote.gone),
      _ => _note(InviteNote.unread),
    };
  }

  /// 過期、收回這些原因，伺服器只告訴受邀的那個信箱。
  Widget _read(Map<String, dynamic> reply) {
    final invite = LedgerInvite.fromJson(reply, token: widget.token);
    if (reply['mine'] != true) {
      return _note(InviteNote.wrong, emailHint: '${reply['emailHint'] ?? ''}');
    }
    final note = switch (reply['state']) {
      'pending' => null,
      'expired' => InviteNote.expired,
      'declined' => InviteNote.refused,
      'revoked' => InviteNote.revoked,
      'accepted' => InviteNote.already,
      _ => InviteNote.gone,
    };
    return note == null
        ? _offer(invite)
        : _note(note, invite: invite, ledgerId: '${reply['ledgerId'] ?? ''}');
  }

  Widget _offer(LedgerInvite invite) => InviteCard(
    invite: invite,
    live: true,
    canWait: true,
    onDone: () => _answered(invite.id),
    onOpen: _open,
  );

  Widget _note(
    InviteNote note, {
    LedgerInvite? invite,
    String emailHint = '',
    String ledgerId = '',
  }) => InviteNoteCard(
    key: ValueKey(note),
    note: note,
    invite: invite,
    emailHint: emailHint,
    ledgerId: ledgerId,
    onClose: _finishLink,
    onRetry: _retry,
    onOpen: _open,
  );
}
