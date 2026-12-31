import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_invites.dart';
import '../../ui/ui.dart';
import '../ledger_screen.dart' show LedgerOption;
import 'confirm_dialog.dart';
import 'edit_sheet.dart';
import 'ledger_end.dart';
import 'ledger_log.dart';
import 'ledger_model.dart';
import 'ledger_sheets.dart';
import 'settings_feed.dart';
import 'settings_parts.dart';

/// 一本帳的內容：你能做什麼、有誰、還在等誰、怎麼離開或刪除。只是看，不會換掉
/// 現在用的那一本。擁有者才看得到管理的部分。
class LedgerDetail extends StatefulWidget {
  const LedgerDetail({
    super.key,
    required this.ledger,
    required this.active,
    required this.onUse,
    required this.onChanged,
    required this.onGone,
    required this.builder,
  });

  final LedgerOption ledger;

  /// 現在記帳用的就是這一本。
  final bool active;
  final VoidCallback onUse;

  /// 名稱、成員或權限變了，清單要重讀。
  final VoidCallback onChanged;

  /// 離開或刪除了，這本帳不會再出現。[message] 是要說的話。
  final void Function(String message) onGone;

  /// 手機是單獨一頁，平板放在清單右邊，排法由外面決定。
  final Widget Function(
    BuildContext context,
    List<Widget> cards,
    Future<void> Function() reload,
  )
  builder;

  @override
  State<LedgerDetail> createState() => _LedgerDetailState();
}

class _LedgerDetailState extends State<LedgerDetail> {
  final _api = ApiClient.instance;

  LedgerOption get _ledger => widget.ledger;
  bool get _owner => _ledger.isShared && _ledger.role == 'owner';

  late final _members = Feed(
    () async => [
      for (final row
          in (await _api.ledgerMembers(_ledger.id))['members'] as List)
        LedgerMember.fromJson((row as Map).cast<String, dynamic>()),
    ],
  );
  late final _invitations = Feed(
    () async => [
      for (final row in await _api.ledgerInvitations(_ledger.id))
        LedgerInvitation.fromJson((row as Map).cast<String, dynamic>()),
    ],
  );
  late final _log = Feed(
    () async => [
      for (final row in await _api.ledgerAudit(_ledger.id))
        LedgerLogEntry.fromJson((row as Map).cast<String, dynamic>()),
    ],
  );

  /// 自己是哪一位。讀不到時只是少寫「你」。
  late final _me = Feed(() async => '${(await _api.me())['id'] ?? ''}');

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(LedgerDetail old) {
    super.didUpdateWidget(old);
    // 剛移交或被改了權限，看得到的部分不同。
    if (old.ledger.role != _ledger.role) unawaited(_load());
  }

  @override
  void dispose() {
    _members.dispose();
    _invitations.dispose();
    _log.dispose();
    _me.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_ledger.isShared) return;
    await loadAll([
      _members,
      if (_me.data == null) _me,
      if (_owner) ...[_invitations, _log],
    ]);
    // 看到成員就知道誰加入了，首頁那一行不用再提。
    if (mounted && _members.error == null) {
      LedgerInvites.instance.closeJoins(_ledger.id);
    }
  }

  void _refresh() {
    if (!mounted) return;
    unawaited(_load());
    widget.onChanged();
  }

  void _say(String text) {
    if (mounted) apToast(context, text);
  }

  void _rename() => openSheet<void>(
    context,
    (_) => LedgerNameSheet(
      page: context,
      now: _ledger.name,
      title: trKey('uiAppSettingsRename'),
      hint: trKey('uiAppSettingsRenameHint'),
      submitLabel: trKey('uiPlanSave'),
      save: (name) =>
          name == _ledger.name ? Future.value() : renameLedger(_ledger, name),
      onUnsure: _refresh,
      onSaved: (name) {
        _refresh();
        _say(trKey('uiAppSettingsRenamed', {'name': name}));
      },
    ),
  );

  /// [again] 是過期或沒有加入的那一份，再邀請一次。
  void _invite([LedgerInvitation? again]) => openSheet<void>(
    context,
    (_) => InviteSheet(
      page: context,
      ledgerId: _ledger.id,
      ledgerName: _ledger.displayName,
      again: again,
      waiting: _invitations.data ?? const [],
      onSent: _refresh,
    ),
  );

  void _openMember(LedgerMember member) => openSheet<void>(
    context,
    (_) => MemberSheet(
      page: context,
      ledgerId: _ledger.id,
      member: member,
      onChanged: _refresh,
      onHand: () => _hand(member),
      onRemove: () => _remove(member),
    ),
  );

  Future<void> _ask(Confirmation item, String done) async {
    if (!await askAndRun(context, item)) return;
    _refresh();
    _say(done);
  }

  Future<void> _hand(LedgerMember member) => _ask(
    Confirmation(
      title: trKey('uiLedgersHandTitle', {'name': member.name}),
      name: _ledger.displayName,
      detail: member.email,
      effects: [
        trKey('uiLedgersHandThem'),
        trKey('uiLedgersHandYou'),
        trKey('uiLedgersHandKeep'),
      ],
      action: trKey('uiLedgersHandAction'),
      run: () => _api.transferLedger(_ledger.id, member.id),
      onUnsure: _refresh,
    ),
    trKey('uiLedgersHanded', {'name': member.name}),
  );

  Future<void> _remove(LedgerMember member) => _ask(
    Confirmation(
      title: trKey('uiLedgersRemoveTitle', {'name': member.name}),
      name: _ledger.displayName,
      detail: member.email,
      effects: [
        trKey('uiLedgersRemoveNow'),
        trKey('uiLedgersRemoveKeep'),
        trKey('uiLedgersRemoveAgain'),
      ],
      action: trKey('uiLedgersRemove'),
      run: () => _api.removeLedgerMember(_ledger.id, member.id),
      onUnsure: _refresh,
    ),
    trKey('uiLedgersRemoved', {'name': member.name}),
  );

  Future<void> _leave() async {
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiLedgersLeaveAsk', {'name': _ledger.displayName}),
        effects: [
          trKey(
            _ledger.readOnly ? 'uiLedgersLeaveNowView' : 'uiLedgersLeaveNow',
          ),
          trKey('uiLedgersLeaveKeep'),
          trKey('uiLedgersLeaveAgain'),
          if (widget.active) trKey('uiLedgersLeaveBack'),
        ],
        action: trKey('uiLedgersLeave'),
        run: () => _api.leaveLedger(_ledger.id),
        unsure: trKey('uiLedgersLeaveUnsure'),
        onUnsure: _refresh,
      ),
    );
    if (done) {
      widget.onGone(trKey('uiLedgersLeft', {'name': _ledger.displayName}));
    }
  }

  Future<void> _delete() async {
    final done = await askDeleteLedger(
      context,
      ledger: _ledger,
      active: widget.active,
      onUnsure: _refresh,
    );
    if (done) {
      widget.onGone(
        trKey('uiAppSettingsLedgerDeleted', {'name': _ledger.displayName}),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_members, _invitations, _log, _me]),
    builder: (context, _) => widget.builder(context, _cards(context), _load),
  );

  List<Widget> _cards(BuildContext context) {
    final ledger = _ledger;
    final members = _members.data;
    return [
      _about(context),
      if (ledger.isShared) ...[
        _people(members),
        if (_owner)
          PendingInvitations(
            ledger: ledger,
            feed: _invitations,
            onChanged: _refresh,
            onInviteAgain: _invite,
          ),
        if (_owner) LedgerLog(feed: _log, members: members ?? const []),
        LedgerEnd(
          ledger: ledger,
          members: members?.length,
          onLeave: _leave,
          onDelete: _delete,
        ),
      ],
    ];
  }

  Widget _about(BuildContext context) {
    final ledger = _ledger;
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(ledger.displayName, style: ApType.title),
          ),
          const SizedBox(height: 2),
          Text(
            ledger.isShared
                ? ledgerRoleYou(ledger.role)
                : trKey('uiLedgersPersonalBody'),
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (widget.active)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      ApIcons.circleCheck,
                      size: 20,
                      color: context.ap.accentText,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        trKey('uiLedgersActive'),
                        style: ApType.body.copyWith(
                          color: context.ap.accentText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                )
              else
                ApButton(
                  label: trKey(
                    ledger.readOnly ? 'uiLedgersUseView' : 'uiLedgersUse',
                  ),
                  onPressed: widget.onUse,
                ),
              if (_owner)
                ApButton.outline(
                  label: trKey('uiAppSettingsRename'),
                  icon: ApIcons.pencil,
                  onPressed: _rename,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _people(List<LedgerMember>? members) => SettingGroup(
    title: trKey('uiLedgersMembers'),
    rows: [
      for (final member in members ?? const <LedgerMember>[])
        SettingRow(
          key: ValueKey('member-${member.id}'),
          name: member.id == _me.data
              ? trKey('uiAppSettingsMemberMe', {'name': member.name})
              : member.name,
          hint: [
            if (member.displayName.isNotEmpty) member.email,
            ledgerRoleDoes(member.role),
          ].join('\n'),
          value: ledgerRoleName(member.role),
          onTap: _owner && member.role != 'owner'
              ? () => _openMember(member)
              : null,
        ),
    ],
    foot: [
      if (_members.error != null)
        UnreadNotice(trKey('uiLedgersMembersUnread'), onRetry: _members.load)
      else if (members == null)
        const SettingBones(count: 2),
      if (_owner && members != null)
        ApButton.outline(
          label: trKey('uiLedgersInvite'),
          icon: ApIcons.userPlus,
          onPressed: _invite,
        ),
    ],
  );
}
