import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_invites.dart';
import '../../ui/ui.dart';
import 'confirm_dialog.dart';
import 'invite_note.dart';
import 'settings_act.dart';
import 'settings_notice.dart';
import 'settings_parts.dart' show bigText;
import 'settings_words.dart';

/// 邀請用的卡片：圖示、標題、說明、按鈕。首頁和「帳本與成員」是同一個樣子，也和網頁相同。
class InviteFrame extends StatelessWidget {
  const InviteFrame({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.body = const [],
    this.problem,
    this.actions = const [],
    this.live = false,
    this.onClose,
  });

  final IconData icon;
  final String title;

  /// 標題下面的小字，例如邀請的人的信箱。
  final String? detail;
  final List<Widget> body;
  final ActProblem? problem;
  final List<Widget> actions;

  /// 使用者就是為了這張卡片來的，出現時馬上朗讀。
  final bool live;

  /// 有給時右上角有 ✕。
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 字放得很大時，寬度留給字。
              if (!bigText(context)) ...[
                ApIconBadge(icon: icon),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Semantics(
                  container: true,
                  liveRegion: live,
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: ConstrainedBox(
                      // 平板上一行太長不好讀。
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(title, style: ApType.section),
                          ),
                          if (detail case final detail? when detail.isNotEmpty)
                            Text(
                              detail,
                              style: ApType.sub.copyWith(color: p.text2),
                            ),
                          for (final (index, line) in body.indexed)
                            Padding(
                              padding: EdgeInsets.only(top: index == 0 ? 6 : 4),
                              child: DefaultTextStyle.merge(
                                style: ApType.body.copyWith(color: p.text2),
                                child: line,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (onClose != null)
                Transform.translate(
                  offset: const Offset(12, -12),
                  child: ApIconButton(
                    icon: ApIcons.x,
                    label: trKey('commonClose'),
                    color: p.text2,
                    onPressed: onClose,
                  ),
                ),
            ],
          ),
          if (problem case final problem?) ...[
            const SizedBox(height: 12),
            ProblemNotice(problem),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}

/// 一份還沒回覆的邀請：誰、哪一本、加入後能做什麼。首頁、「帳本與成員」和從連結打開的
/// 都是這一張。
///
/// 名稱是別人自己取的，所以一定同時寫出對方的信箱。按了加入才發現不行時，
/// 原因寫在原地，不讓卡片自己不見。
class InviteCard extends StatefulWidget {
  const InviteCard({
    super.key,
    required this.invite,
    this.canWait = false,
    this.more = 0,
    this.onMore,
    this.live = false,
    this.onDone,
    required this.onOpen,
  });

  final LedgerInvite invite;

  /// 有沒有「晚點再說」。
  final bool canWait;

  /// 另外還有幾份。
  final int more;
  final VoidCallback? onMore;
  final bool live;

  /// 收起來、拒絕了，或看過不能加入的原因。
  final VoidCallback? onDone;
  final OpenLedger onOpen;

  @override
  State<InviteCard> createState() => _InviteCardState();
}

class _InviteCardState extends State<InviteCard> {
  final _invites = LedgerInvites.instance;
  final _act = Act();
  InviteNote? _note;

  @override
  void dispose() {
    _act.dispose();
    super.dispose();
  }

  Future<void> _accept() async {
    final InviteCard(:invite, :onOpen) = widget;
    JoinedLedger? joined;
    InviteNote? note;
    await _act.run(
      () async {
        try {
          joined = await _invites.accept(invite);
        } on ApiException catch (error) {
          if (error.serverOld) rethrow;
          note = switch (error.statusCode) {
            403 => InviteNote.wrong,
            404 => InviteNote.gone,
            409 => InviteNote.already, // 比較舊的伺服器不讓人加入第二次
            _ => null,
          };
          if (note == null) rethrow;
        }
      },
      unsure: trKey('uiLedgersJoinUnsure'),
      onUnsure: () => _invites.hold(invite),
    );
    if (joined case final ledger?) {
      unawaited(apHaptic(ApHaptic.saved));
      await onOpen(ledger, welcome: true);
    } else if (note != null) {
      _invites.hold(invite);
      if (mounted) setState(() => _note = note);
    }
  }

  void _closeNote() {
    _invites.drop(widget.invite);
    widget.onDone?.call();
  }

  /// 結果說在頁面上，這張卡片那時可能已經收起來了。
  BuildContext get _page => Navigator.of(context).context;

  Future<void> _decline() async {
    final page = _page;
    final InviteCard(:invite, :onDone) = widget;
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiLedgersJoinDeclineTitle'),
        name: invite.ledgerName,
        detail: invite.inviterEmail,
        effects: [
          trKey('uiLedgersJoinDeclineGone'),
          trKey('uiLedgersJoinDeclineTold'),
          trKey('uiLedgersJoinDeclineAgain'),
        ],
        action: trKey('uiLedgersJoinDeclineAction'),
        danger: false,
        run: () => _invites.decline(invite),
        unsure: trKey('uiLedgersJoinDeclineUnsure'),
        onUnsure: () => _invites.refresh(force: true),
      ),
    );
    if (!done) return;
    onDone?.call();
    if (!page.mounted) return;
    apToast(
      page,
      trKey('uiLedgersJoinDeclined', {'ledger': invite.ledgerName}),
    );
  }

  void _wait() {
    apToast(_page, trKey('uiLedgersJoinLaterDone'));
    _invites.later(widget.invite);
    widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (_note case final note?) {
      return InviteNoteCard(
        note: note,
        invite: widget.invite,
        onClose: _closeNote,
        onOpen: widget.onOpen,
      );
    }
    return ListenableBuilder(
      listenable: _act,
      builder: (context, _) => widget.invite.known ? _known() : _unread(),
    );
  }

  Widget get _join => ApButton(
    label: trKey('uiLedgersJoinAccept'),
    busy: _act.busy,
    onPressed: _accept,
  );

  Widget _known() {
    final InviteCard(:invite, :more) = widget;
    final p = context.ap;
    final busy = _act.busy;
    final soon = _invites.endsSoon(invite);
    return InviteFrame(
      icon: ApIcons.mail,
      title: trKey('uiLedgersJoinFrom', {
        'name': invite.inviter,
        'ledger': invite.ledgerName,
      }),
      detail: invite.inviterName.isEmpty ? null : invite.inviterEmail,
      live: widget.live,
      body: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: trKey(
                  invite.readOnly
                      ? 'uiLedgersJoinCanViewer'
                      : 'uiLedgersJoinCanEditor',
                ),
                style: TextStyle(color: p.text),
              ),
              TextSpan(text: trKey('uiLedgersJoinSeen')),
            ],
          ),
        ),
        Text(
          trKey(soon ? 'uiLedgersJoinSoon' : 'uiLedgersJoinUntil', {
            'when': untilWords(invite.expiresAt),
          }),
          style: ApType.sub.copyWith(
            color: soon ? p.text : null,
            fontWeight: soon ? FontWeight.w600 : null,
          ),
        ),
      ],
      problem: _act.problem,
      actions: [
        _join,
        if (widget.canWait)
          ApButton.outline(
            label: trKey('uiLedgersJoinLater'),
            onPressed: busy ? null : _wait,
          ),
        Semantics(
          label: trKey('uiLedgersJoinDeclineName', {
            'ledger': invite.ledgerName,
          }),
          button: true,
          enabled: !busy,
          excludeSemantics: true,
          onTap: busy ? null : _decline,
          child: ApButton.text(
            label: trKey('uiLedgersJoinDecline'),
            onPressed: busy ? null : _decline,
          ),
        ),
        if (more > 0)
          ApButton.text(
            label: trKey('uiLedgersJoinMore', {'count': more}),
            onPressed: widget.onMore,
          ),
      ],
    );
  }

  /// 伺服器比 App 舊，加入以前不知道是誰、哪一本，也還不能拒絕。
  Widget _unread() => InviteFrame(
    icon: ApIcons.mail,
    title: trKey('uiLedgersJoinTitle'),
    live: widget.live,
    body: [Text(trKey('uiLedgersJoinBody'))],
    problem: _act.problem,
    actions: [
      _join,
      ApButton.outline(
        label: trKey('uiSettingsNotNow'),
        onPressed: _act.busy ? null : widget.onDone,
      ),
    ],
  );
}

/// 還在讀邀請。高度和卡片差不多，換上內容時不會跳。
class InviteReading extends StatelessWidget {
  const InviteReading({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    label: trKey('uiLedgersJoinReading'),
    excludeSemantics: true,
    child: const ApCard(
      child: ApSkeleton(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ApBone(width: 40, height: 40, radius: ApCorner.control),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: 4),
                  ApBone(width: 200, height: 18),
                  SizedBox(height: 8),
                  ApBone(width: 130, height: 12),
                  SizedBox(height: 16),
                  ApBone(),
                  SizedBox(height: 8),
                  ApBone(),
                  SizedBox(height: 74),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
