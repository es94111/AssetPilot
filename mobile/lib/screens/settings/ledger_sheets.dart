import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart' show AddRefusal;
import 'edit_sheet.dart';
import 'ledger_model.dart';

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

/// 寄邀請信。連結只會出現在信裡，這裡拿不到。
Future<void> sendInvite(String ledgerId, String email, String role) async {
  try {
    await ApiClient.instance.inviteLedgerMember(ledgerId, email, role);
  } on ApiException catch (error) {
    // 伺服器明確說寄不出去，邀請也收回了，不是不確定。
    if (error.statusCode != 503) rethrow;
    throw AddRefusal(trKey('uiLedgersInviteMailDown'));
  }
}

class InviteSheet extends StatefulWidget {
  const InviteSheet({
    super.key,
    required this.page,
    required this.ledgerId,
    required this.onSent,
  });

  final BuildContext page;
  final String ledgerId;
  final VoidCallback onSent;

  @override
  State<InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<InviteSheet> {
  final _email = TextEditingController();
  String _role = 'editor';
  bool _bad = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditSheet(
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
    save: () => sendInvite(widget.ledgerId, _email.text.trim(), _role),
    unsure: trKey('uiLedgersInviteUnsure'),
    onUnsure: widget.onSent,
    onSaved: () {
      widget.onSent();
      if (widget.page.mounted) {
        apToast(
          widget.page,
          trKey('uiLedgersInviteSent', {'email': _email.text.trim()}),
        );
      }
    },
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
