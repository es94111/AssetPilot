import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart' show AddRefusal;
import 'edit_sheet.dart';
import 'invite_share.dart';
import 'ledger_model.dart';
import 'settings_act.dart';
import 'settings_notice.dart';

List<(String, String, String?)> _roles() => [
  for (final role in ['editor', 'viewer'])
    (role, ledgerRoleName(role), ledgerRoleDoes(role)),
];

/// 帳本名稱：建立與改名共用。
class LedgerNameSheet extends StatefulWidget {
  const LedgerNameSheet({
    super.key,
    required this.page,
    this.now = '',
    required this.title,
    required this.hint,
    required this.submitLabel,
    required this.save,
    required this.onSaved,
    this.unsure,
    required this.onUnsure,
  });

  final BuildContext page;
  final String now;
  final String title, hint, submitLabel;
  final Future<void> Function(String name) save;
  final ValueChanged<String> onSaved;
  final String? unsure;
  final VoidCallback onUnsure;

  @override
  State<LedgerNameSheet> createState() => _LedgerNameSheetState();
}

class _LedgerNameSheetState extends State<LedgerNameSheet> {
  late final _name = TextEditingController(text: widget.now);
  bool _missing = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditSheet(
    page: widget.page,
    title: widget.title,
    hint: widget.hint,
    submitLabel: widget.submitLabel,
    valid: () {
      setState(() => _missing = _name.text.trim().isEmpty);
      return !_missing;
    },
    save: () => widget.save(_name.text.trim()),
    unsure: widget.unsure,
    onUnsure: widget.onUnsure,
    onSaved: () => widget.onSaved(_name.text.trim()),
    children: [
      ApField(
        label: trKey('uiLedgersCreateName'),
        controller: _name,
        helper: trKey('uiAppSettingsLedgerNameHint'),
        inputFormatters: [LengthLimitingTextInputFormatter(80)],
        error: _missing ? trKey('uiLedgersCreateNeeded') : null,
        onChanged: (_) {
          if (_missing) setState(() => _missing = false);
        },
      ),
    ],
  );
}

/// 寄出邀請以後的結果。
enum InviteMail {
  sent,

  /// 邀請建立了，信沒有寄出去。對方登入還是看得到。
  failed,

  /// 一天內寄給這個信箱太多次，沒有再寄。之前的邀請還在。
  tooSoon,

  /// 伺服器比 App 舊，對方只能從信裡的連結加入。
  linkOnly,
}

/// 寄邀請信。連結只會出現在信裡，這裡拿不到。
///
/// [waiting] 是對方已經有這本帳的邀請。這時寄太多次不算失敗，還可以自己傳文字給他。
Future<InviteMail> sendInvite(
  String ledgerId,
  String email,
  String role, {
  required bool waiting,
}) async {
  try {
    final reply = await ApiClient.instance.inviteLedgerMember(
      ledgerId,
      email,
      role,
    );
    return switch (reply['mailed']) {
      true => InviteMail.sent,
      false => InviteMail.failed,
      _ => InviteMail.linkOnly,
    };
  } on ApiException catch (error) {
    if (waiting && error.code == 'invitation_too_soon') {
      return InviteMail.tooSoon;
    }
    // 比較舊的伺服器：信寄不出去時邀請也收回了，不是不確定。
    if (error.statusCode == 503) {
      throw AddRefusal(trKey('uiLedgersInviteMailDown'));
    }
    rethrow;
  }
}

/// 邀請成員：填信箱和權限，寄出後同一個面板換成「跟對方說一聲」。
class InviteSheet extends StatefulWidget {
  const InviteSheet({
    super.key,
    required this.page,
    required this.ledgerId,
    required this.ledgerName,
    this.again,
    this.waiting = const [],
    required this.onSent,
  });

  final BuildContext page;
  final String ledgerId, ledgerName;

  /// 再邀請一次：信箱和權限先填好。
  final LedgerInvitation? again;

  /// 還在等誰加入。寄太多次時，已經在等的人還是可以傳文字給他。
  final List<LedgerInvitation> waiting;
  final VoidCallback onSent;

  @override
  State<InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<InviteSheet> {
  late final _email = TextEditingController(text: widget.again?.email);
  late String _role = widget.again?.role ?? 'editor';
  bool _bad = false;
  InviteMail? _mail;

  /// 寄出了，換成下一步。
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    _mail = await sendInvite(
      widget.ledgerId,
      email,
      _role,
      waiting: widget.waiting.any(
        (item) =>
            item.pending && item.email.toLowerCase() == email.toLowerCase(),
      ),
    );
  }

  void _onSaved() {
    final InviteSheet(:page, :onSent) = widget;
    onSent();
    if (!mounted) return;
    if (_mail != InviteMail.linkOnly) return setState(() => _sent = true);
    apClose(context);
    if (!page.mounted) return;
    apToast(page, trKey('uiLedgersInviteSent', {'email': _email.text.trim()}));
  }

  @override
  Widget build(BuildContext context) => ApStep(
    index: _sent ? 1 : 0,
    child: _sent
        ? TellSheet(
            title: trKey(
              _mail == InviteMail.tooSoon
                  ? 'uiLedgersShareTitle'
                  : 'uiLedgersSentTitle',
            ),
            ledgerName: widget.ledgerName,
            email: _email.text.trim(),
            mail: _mail,
          )
        : _form(),
  );

  Widget _form() => EditSheet(
    page: widget.page,
    title: trKey('uiLedgersInvite'),
    hint: trKey('uiLedgersInviteBody'),
    submitLabel: trKey('uiLedgersInviteSend'),
    valid: () {
      final ok = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
          .hasMatch(_email.text.trim());
      setState(() => _bad = !ok);
      return ok;
    },
    save: _send,
    unsure: trKey('uiLedgersInviteUnsure'),
    onUnsure: widget.onSent,
    stays: true,
    onSaved: _onSaved,
    children: [
      ApField(
        label: trKey('uiLedgersInviteEmail'),
        controller: _email,
        hint: 'name@example.com',
        keyboardType: TextInputType.emailAddress,
        error: _bad ? trKey('uiLedgersInviteNeeded') : null,
        onChanged: (_) {
          if (_bad) setState(() => _bad = false);
        },
      ),
      ChoiceList<String>(
        label: trKey('uiLedgersInviteRole'),
        options: _roles(),
        value: _role,
        onChanged: (role) => setState(() => _role = role),
      ),
      Text(
        trKey('uiLedgersCanSee'),
        style: ApType.body.copyWith(color: context.ap.text2),
      ),
    ],
  );
}

/// 跟對方說一聲：剛寄出邀請，或再提醒一次。
class TellSheet extends StatelessWidget {
  const TellSheet({
    super.key,
    required this.title,
    required this.ledgerName,
    required this.email,
    this.mail,
    this.share = true,
    this.problem,
    this.action,
  });

  final String title, ledgerName, email;

  /// 剛才寄信的結果，還沒寄時是 null。
  final InviteMail? mail;

  /// 對方登入就看得到邀請時，才有文字可以傳。
  final bool share;
  final ActProblem? problem;

  /// 另外能做的事，例如再寄一次信。
  final Widget? action;

  @override
  Widget build(BuildContext context) => ApSheet(
    title: title,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Semantics(
            container: true,
            liveRegion: mail != null,
            child: Text(switch (mail) {
              InviteMail.sent || InviteMail.linkOnly => trKey(
                share ? 'uiLedgersSentBody' : 'uiLedgersInviteSent',
                {'email': email},
              ),
              InviteMail.failed => trKey('uiLedgersSentNoMail', {
                'email': email,
              }),
              InviteMail.tooSoon => trKey('uiLedgersInviteTooSoon'),
              null =>
                share ? trKey('uiLedgersShareBody', {'email': email}) : email,
            }, style: ApType.body.copyWith(color: context.ap.text2)),
          ),
          if (share) InviteShare(ledgerName: ledgerName, email: email),
          if (problem != null) ProblemNotice(problem!),
          ?action,
          ApButton.outline(
            label: trKey('uiAppDone'),
            large: true,
            onPressed: () => apClose(context),
          ),
        ],
      ),
    ),
  );
}

/// 再提醒等待中的人：傳文字給他，或再寄一次信。
class RemindSheet extends StatefulWidget {
  const RemindSheet({
    super.key,
    required this.ledgerId,
    required this.ledgerName,
    required this.item,
    required this.onSent,
  });

  final String ledgerId, ledgerName;
  final LedgerInvitation item;
  final VoidCallback onSent;

  @override
  State<RemindSheet> createState() => _RemindSheetState();
}

class _RemindSheetState extends State<RemindSheet> {
  final _act = Act();
  InviteMail? _mail;

  @override
  void dispose() {
    _act.dispose();
    super.dispose();
  }

  Future<void> _resend() async {
    final RemindSheet(:ledgerId, :item, :onSent) = widget;
    _mail = null; // 上一次的結果不能和這一次的混在一起
    final done = await _act.run(
      () async => _mail = await sendInvite(
        ledgerId,
        item.email,
        item.role,
        waiting: true,
      ),
      unsure: trKey('uiLedgersInviteUnsure'),
      onUnsure: onSent,
    );
    if (done) onSent();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _act,
    builder: (context, _) => TellSheet(
      title: trKey('uiLedgersShareTitle'),
      ledgerName: widget.ledgerName,
      email: widget.item.email,
      mail: _mail,
      share: widget.item.status.isNotEmpty,
      problem: _act.problem,
      action: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ApButton.outline(
          label: trKey('uiLedgersShareMail'),
          icon: ApIcons.mail,
          busy: _act.busy,
          onPressed: _resend,
        ),
      ),
    ),
  );
}

/// 一位成員：改權限、把帳本交出去、移除。只有擁有者打得開。
class MemberSheet extends StatefulWidget {
  const MemberSheet({
    super.key,
    required this.page,
    required this.ledgerId,
    required this.member,
    required this.onChanged,
    required this.onHand,
    required this.onRemove,
  });

  final BuildContext page;
  final String ledgerId;
  final LedgerMember member;
  final VoidCallback onChanged;
  final VoidCallback onHand, onRemove;

  @override
  State<MemberSheet> createState() => _MemberSheetState();
}

class _MemberSheetState extends State<MemberSheet> {
  late String _role = widget.member.role == 'viewer' ? 'viewer' : 'editor';

  bool get _same => _role == widget.member.role;

  void _leaveFor(VoidCallback next) {
    Navigator.pop(context);
    next();
  }

  @override
  Widget build(BuildContext context) => EditSheet(
    page: widget.page,
    title: widget.member.name,
    hint: widget.member.displayName.isEmpty ? null : widget.member.email,
    submitLabel: trKey('uiLedgersSaveRole'),
    save: () async {
      if (_same) return;
      await ApiClient.instance.setLedgerMemberRole(
        widget.ledgerId,
        widget.member.id,
        _role,
      );
    },
    onUnsure: widget.onChanged,
    onSaved: () {
      if (_same) return;
      widget.onChanged();
      if (widget.page.mounted) {
        apToast(
          widget.page,
          trKey('uiLedgersRoleSaved', {
            'name': widget.member.name,
            'role': ledgerRoleName(_role),
          }),
        );
      }
    },
    foot: [
      Divider(height: 1, color: context.ap.line),
      Text(
        trKey('uiLedgersHandHint'),
        style: ApType.body.copyWith(color: context.ap.text2),
      ),
      ApButton.outline(
        label: trKey('uiLedgersHand'),
        onPressed: () => _leaveFor(widget.onHand),
      ),
      ApButton.danger(
        label: trKey('uiLedgersRemove'),
        onPressed: () => _leaveFor(widget.onRemove),
      ),
    ],
    children: [
      ChoiceList<String>(
        label: trKey('uiLedgersInviteRole'),
        options: _roles(),
        value: _role,
        onChanged: (role) => setState(() => _role = role),
      ),
    ],
  );
}
