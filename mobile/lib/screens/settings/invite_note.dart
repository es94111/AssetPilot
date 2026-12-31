import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_invites.dart';
import '../../platform/deep_link_service.dart';
import '../../platform/share_text.dart' show copyText;
import '../../ui/ui.dart';
import '../ledger_title.dart' show knownLedgerOptions;
import 'confirm_identity.dart' show confirmMailbox;
import 'invite_card.dart';
import 'settings_feed.dart';
import 'settings_notice.dart' show signInAgain;
import 'settings_words.dart';

/// 換到這本帳，回到它的首頁。[welcome] 是剛加入，首頁最上面說明一次。
typedef OpenLedger = Future<void> Function(
  JoinedLedger ledger, {
  required bool welcome,
});

/// 連結打開了，或按了加入，卻不能直接加入的原因。
enum InviteNote {
  /// 網址被切斷。
  broken,

  /// 伺服器不說為什麼：不是寄給這個信箱的，或根本沒有這份邀請。
  gone,

  /// 寄給別的信箱。
  wrong,
  expired,
  revoked,

  /// 自己拒絕過。
  refused,

  /// 已經在這本帳裡。
  already,

  /// 從擁有者自己傳的網址來，但這個信箱沒有邀請。
  none,

  /// 連不上，還不知道。
  unread,
}

/// Apple「隱藏我的電子郵件」產生的轉寄信箱，一定和邀請上寫的不一樣。
bool _relayed(String email) =>
    email.endsWith('@privaterelay.appleid.com') ||
    email.endsWith('@private.icloud.com');

/// 不能直接加入：說原因，再給走得通的下一步。
class InviteNoteCard extends StatefulWidget {
  const InviteNoteCard({
    super.key,
    required this.note,
    this.invite,
    this.emailHint = '',
    this.ledgerId = '',
    required this.onClose,
    this.onRetry,
    required this.onOpen,
  });

  final InviteNote note;

  /// 是哪一份。只有用受邀的信箱登入時，伺服器才說。
  final LedgerInvite? invite;

  /// 遮住一部分的受邀信箱。
  final String emailHint;

  /// 已經加入時才有。
  final String ledgerId;
  final VoidCallback onClose;
  final VoidCallback? onRetry;
  final OpenLedger onOpen;

  @override
  State<InviteNoteCard> createState() => _InviteNoteCardState();
}

class _InviteNoteCardState extends State<InviteNoteCard> {
  final _api = ApiClient.instance;

  /// 現在用哪個信箱登入。
  late final _me = Feed(() async => '${(await _api.me())['email'] ?? ''}');

  /// 要換一個帳號，或請對方改邀請現在這個信箱。
  bool get _otherAccount =>
      widget.note == InviteNote.wrong || widget.note == InviteNote.none;

  @override
  void initState() {
    super.initState();
    if (_otherAccount) _me.load();
  }

  @override
  void dispose() {
    _me.dispose();
    super.dispose();
  }

  Future<void> _copyMine() async {
    final done = await copyText(_me.data ?? '');
    if (!mounted) return;
    apToast(
      context,
      trKey(done ? 'uiLedgersShareCopied' : 'uiAppApiCopyFailed'),
      kind: done ? ApToastKind.success : ApToastKind.error,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_me, _api.ledgerRows]),
    // 要寫出現在的信箱，讀到再顯示，內容才不會換來換去。
    builder: (context, _) =>
        _otherAccount && _me.waiting ? const InviteReading() : _card(),
  );

  Widget _card() {
    final InviteNoteCard(:note, :emailHint, :onClose, :onOpen) = widget;
    final invite = widget.invite;
    final mail = _me.data ?? '';
    final about = {
      'name': invite?.inviter ?? '',
      'ledger': invite?.ledgerName ?? '',
      'when': whenWords(invite?.expiresAt ?? 0),
    };
    // 加入以後又點了一次同一個連結，多半是想打開來看。
    final joined = [
      if (note == InviteNote.none)
        for (final ledger in knownLedgerOptions())
          if (ledger.isShared && ledger.role != 'owner')
            (
              id: ledger.id,
              name: ledger.displayName,
              readOnly: ledger.readOnly,
            ),
    ];
    final JoinedLedger? target = switch (note) {
      InviteNote.already when widget.ledgerId.isNotEmpty => (
        id: widget.ledgerId,
        name: invite?.ledgerName ?? '',
        readOnly: invite?.readOnly ?? false,
      ),
      _ => joined.length == 1 ? joined.single : null,
    };
    final (icon, title, text) = switch (note) {
      InviteNote.broken => (
        ApIcons.mailX,
        trKey('uiLedgersJoinBrokenTitle'),
        trKey('uiLedgersJoinBroken'),
      ),
      InviteNote.gone => (
        ApIcons.mailX,
        trKey('uiLedgersJoinGoneTitle'),
        trKey('uiLedgersJoinGone'),
      ),
      InviteNote.expired => (
        ApIcons.mailX,
        trKey('uiLedgersJoinExpiredTitle'),
        trKey('uiLedgersJoinExpired', about),
      ),
      InviteNote.revoked => (
        ApIcons.mailX,
        trKey('uiLedgersJoinRevokedTitle'),
        trKey('uiLedgersJoinRevoked', about),
      ),
      InviteNote.refused => (
        ApIcons.mailX,
        trKey('uiLedgersJoinRefusedTitle'),
        trKey('uiLedgersJoinRefused', about),
      ),
      InviteNote.already => (
        ApIcons.mailCheck,
        trKey('uiLedgersJoinAlreadyTitle'),
        trKey('uiLedgersJoinAlready'),
      ),
      InviteNote.wrong => (
        ApIcons.mailQuestionMark,
        trKey('uiLedgersJoinWrongTitle'),
        mail.isEmpty || emailHint.isEmpty
            ? trKey('uiEntryLoginInviteAny')
            : trKey('uiLedgersJoinWrong', {'to': emailHint, 'email': mail}),
      ),
      InviteNote.none => (
        ApIcons.mailQuestionMark,
        trKey('uiLedgersJoinNoneTitle'),
        mail.isEmpty
            ? trKey('uiEntryLoginInviteAny')
            : trKey('uiLedgersJoinNone', {'email': mail}),
      ),
      InviteNote.unread => (
        ApIcons.wifiOff,
        trKey('uiLedgersJoinTitle'),
        trKey('uiLedgersJoinUnread'),
      ),
    };
    return InviteFrame(
      icon: icon,
      title: title,
      detail: note == InviteNote.already ? invite?.ledgerName : null,
      live: true,
      body: [
        if (joined.isNotEmpty)
          Text(
            trKey('uiLedgersJoinNoneIn', {
              'ledger': joined.map((ledger) => ledger.name).join('」、「'),
            }),
            style: TextStyle(color: context.ap.text),
          ),
        Text(text),
        if (_otherAccount && _relayed(mail)) Text(trKey('uiLedgersJoinRelay')),
        if (_otherAccount && joined.isEmpty)
          Text(trKey('uiLedgersJoinWrongAsk')),
      ],
      actions: [
        if (target != null)
          ApButton.soft(
            label: trKey('uiLedgersJoinOpen'),
            onPressed: () => onOpen(target, welcome: false),
          ),
        if (widget.onRetry != null && note == InviteNote.unread)
          ApButton.soft(label: trKey('uiAppRetry'), onPressed: widget.onRetry),
        if (_otherAccount)
          target == null
              ? ApButton.soft(
                  label: trKey('uiLedgersJoinSwitch'),
                  onPressed: () => signInAgain(context),
                )
              : ApButton.outline(
                  label: trKey('uiLedgersJoinSwitch'),
                  onPressed: () => signInAgain(context),
                ),
        if (_otherAccount && joined.isEmpty && mail.isNotEmpty)
          ApButton.outline(
            label: trKey('uiLedgersJoinCopyMine'),
            onPressed: _copyMine,
          ),
        _otherAccount
            ? ApButton.text(
                label: trKey('uiLedgersJoinClose'),
                onPressed: onClose,
              )
            : ApButton.outline(
                label: trKey('uiLedgersJoinClose'),
                onPressed: onClose,
              ),
      ],
    );
  }
}

/// 有邀請寄到這個信箱，但伺服器還不能確定信箱是登入的人的（很早以前建立的帳號，
/// 或更新以後還沒有重新登入過）。證明以後才看得到內容，所以只說怎麼證明。
class UnverifiedInvite extends StatefulWidget {
  const UnverifiedInvite({
    super.key,
    this.live = false,
    this.canWait = false,
    this.onDone,
  });

  final bool live, canWait;
  final VoidCallback? onDone;

  @override
  State<UnverifiedInvite> createState() => _UnverifiedInviteState();
}

class _UnverifiedInviteState extends State<UnverifiedInvite> {
  static final _shared = Uri.parse('assetpilot://ledger/invites');
  final _invites = LedgerInvites.instance;
  bool _busy = false;

  Future<void> _prove() async {
    setState(() => _busy = true);
    final proved = await confirmMailbox(context);
    if (proved == true) {
      await _invites.refresh(force: true);
      if (mounted && _invites.unverified > 0) {
        apToast(
          context,
          trKey('uiAppLedgersOtherMailbox'),
          kind: ApToastKind.error,
        );
      }
    } else if (proved == null && mounted) {
      await _signInWithIt();
    }
    if (mounted) setState(() => _busy = false);
  }

  /// 沒有綁 Google 或 Apple，只能登出再用那個信箱登入。登入以後接著打開邀請。
  Future<void> _signInWithIt() async {
    final links = DeepLinkService.instance;
    final open = links.isInviteOpen(_shared);
    links.inviteOpened(_shared);
    await signInAgain(context);
    if (!open && ApiClient.instance.isLoggedIn) links.inviteClosed(_shared);
  }

  void _wait() {
    apHoldTap(context);
    apToast(Navigator.of(context).context, trKey('uiLedgersJoinLaterDone'));
    _invites.later();
    widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) => InviteFrame(
    icon: ApIcons.mailQuestionMark,
    title: trKey('uiLedgersJoinUnverifiedTitle'),
    live: widget.live,
    body: [Text(trKey('uiLedgersJoinUnverified'))],
    actions: [
      ApButton.soft(
        label: trKey('settingsAccountReauthRelogin'),
        busy: _busy,
        onPressed: _prove,
      ),
      if (widget.canWait)
        ApButton.outline(
          label: trKey('uiLedgersJoinLater'),
          onPressed: _busy ? null : _wait,
        ),
    ],
  );
}
