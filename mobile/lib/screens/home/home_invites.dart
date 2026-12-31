import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_invites.dart';
import '../../ui/ui.dart';
import '../settings/invite_card.dart';
import '../settings/invite_note.dart';
import '../settings/settings_words.dart' show untilWords;
import 'home_actions.dart';

/// 天空下面的第一張卡：剛加入帳本的說明，或別人寄給我的邀請。有人加入我的帳本時，
/// 再多一行。
///
/// 和目前選哪本帳、首頁讀到了沒有都無關，所以放在首頁的內容外面。
class HomeInvites extends StatelessWidget {
  const HomeInvites({super.key, required this.actions});

  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final invites = LedgerInvites.instance;
    final welcome = invites.welcome;
    final invite = invites.expanded;
    final joins = invites.joins;
    return ApCardStack(
      gap: 10,
      play: welcome != null,
      cards: [
        // 剛加入時先看說明，其他的邀請收在待處理。
        if (welcome != null)
          _Welcome(
            key: ValueKey('welcome-${welcome.id}'),
            ledger: welcome,
            actions: actions,
          )
        else if (invite != null)
          InviteCard(
            key: ValueKey('invite-${invite.id}'),
            invite: invite,
            canWait: true,
            more: invites.open.length - 1,
            onMore: actions.openInvites,
            onOpen: invites.enter,
          )
        else if (invites.expandsUnverified)
          const UnverifiedInvite(
            key: ValueKey('invite-unverified'),
            canWait: true,
          ),
        if (joins.isNotEmpty)
          _Joined(key: const ValueKey('joined'), joins, actions: actions),
      ],
    );
  }
}

/// 加入以後的說明，只出現一次。最容易出的錯是把自己的帳記進共用帳本，所以一定寫出
/// 現在記的會放進哪裡、怎麼換回來。
class _Welcome extends StatelessWidget {
  const _Welcome({super.key, required this.ledger, required this.actions});

  final JoinedLedger ledger;
  final HomeActions actions;

  /// 按了任何一顆都算看過了。
  void _go(VoidCallback next) {
    LedgerInvites.instance.closeWelcome();
    next();
  }

  @override
  Widget build(BuildContext context) => InviteFrame(
    icon: ApIcons.users,
    title: trKey('uiLedgersWelcomeTitle', {'ledger': ledger.name}),
    live: true,
    onClose: LedgerInvites.instance.closeWelcome,
    body: [
      Text(
        trKey(
          ledger.readOnly ? 'uiLedgersWelcomeViewer' : 'uiLedgersWelcomeEditor',
        ),
      ),
    ],
    actions: [
      if (!ledger.readOnly)
        ApButton.soft(
          label: trKey('mobileLegacyAddTransaction'),
          onPressed: () => _go(actions.addTransaction),
        ),
      ApButton.outline(
        label: trKey('uiLedgersWelcomeMembers'),
        onPressed: () => _go(() => actions.openMembers(ledger.id)),
      ),
      ApButton.text(
        label: trKey('uiShellToPersonal'),
        onPressed: () => _go(actions.openPersonal),
      ),
    ],
  );
}

/// 有人加入我的帳本了。點了去看成員，按 ✕ 就收起來。
///
/// 在眼前停留一下就算看過了：這次先留著，下次回到首頁才不見。
class _Joined extends StatefulWidget {
  const _Joined(this.joins, {super.key, required this.actions});

  final List<LedgerJoin> joins;
  final HomeActions actions;

  @override
  State<_Joined> createState() => _JoinedState();
}

class _JoinedState extends State<_Joined> {
  static const _glance = Duration(seconds: 3);

  /// 一次最多列幾個人，其他的到帳本頁看。
  static const _most = 3;

  Timer? _timer;

  /// 換到別的分頁時不算在看。
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watch();
  }

  /// 又有人加入時重新計時。
  @override
  void didUpdateWidget(_Joined old) {
    super.didUpdateWidget(old);
    if (old.joins.length != widget.joins.length) _watch();
  }

  void _watch() {
    _timer?.cancel();
    if (Visibility.of(context)) {
      _timer = Timer(_glance, LedgerInvites.instance.sawJoins);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ApCard(
    padding: EdgeInsets.zero,
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final join in widget.joins.take(_most))
                ApRow(
                  leading: Icon(
                    ApIcons.userRoundCheck,
                    size: 22,
                    color: context.ap.text2,
                  ),
                  title: trKey('uiLedgersMemberJoined', {
                    'name': join.who,
                    'ledger': join.ledgerName,
                  }),
                  padding: const EdgeInsets.only(left: 16),
                  onTap: () => widget.actions.openMembers(join.ledgerId),
                ),
            ],
          ),
        ),
        ApIconButton(
          icon: ApIcons.x,
          label: trKey('commonClose'),
          color: context.ap.text2,
          onPressed: () {
            apHoldTap(context);
            LedgerInvites.instance.closeJoins();
          },
        ),
        const SizedBox(width: 4),
      ],
    ),
  );
}

/// 鈴鐺的清單和切換帳本的面板裡，還沒回覆的邀請怎麼寫。
List<({String title, String hint})> inviteLines(LedgerInvites invites) => [
  ...switch (invites.open) {
    [] => const [],
    [final only] => [
      (
        title: trKey('uiLedgersJoinFrom', {
          'name': only.inviter,
          'ledger': only.ledgerName,
        }),
        hint: trKey('uiShellTodoInviteHint', {
          'when': untilWords(only.expiresAt),
        }),
      ),
    ],
    final some => [
      (
        title: trKey('uiShellTodoInvites', {'count': some.length}),
        hint: some.map((invite) => invite.ledgerName).join('、'),
      ),
    ],
  },
  if (invites.unverified > 0)
    (
      title: trKey('uiLedgersJoinUnverifiedTitle'),
      hint: trKey('uiLedgersJoinUnverified'),
    ),
];
