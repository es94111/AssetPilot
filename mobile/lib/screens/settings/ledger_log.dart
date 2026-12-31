import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../ledger_screen.dart' show LedgerOption;
import 'confirm_dialog.dart';
import 'edit_sheet.dart' show openSheet;
import 'ledger_model.dart';
import 'ledger_sheets.dart';
import 'settings_act.dart';
import 'settings_feed.dart';
import 'settings_parts.dart';
import 'settings_words.dart';

/// 還沒加入的人：等待中的可以再提醒或收回，過期和選擇不加入的可以再邀請一次。
class PendingInvitations extends StatelessWidget {
  const PendingInvitations({
    super.key,
    required this.ledger,
    required this.feed,
    required this.onChanged,
    required this.onInviteAgain,
  });

  final LedgerOption ledger;
  final Feed<List<LedgerInvitation>> feed;
  final VoidCallback onChanged;
  final ValueChanged<LedgerInvitation> onInviteAgain;

  void _remind(BuildContext context, LedgerInvitation item) => openSheet<void>(
    context,
    (_) => RemindSheet(
      ledgerId: ledger.id,
      ledgerName: ledger.displayName,
      item: item,
      onSent: onChanged,
    ),
  );

  Future<void> _revoke(BuildContext context, LedgerInvitation item) async {
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiLedgersRevokeTitle'),
        name: item.email,
        effects: [
          trKey('uiLedgersRevokeEffect'),
          trKey('uiLedgersRevokeAgain'),
        ],
        action: trKey('uiLedgersRevoke'),
        run: () => goneIsDone(
          () => ApiClient.instance.revokeLedgerInvitation(ledger.id, item.id),
        ),
        onUnsure: onChanged,
      ),
    );
    if (!done) return;
    onChanged();
    if (context.mounted) apToast(context, trKey('uiLedgersRevoked'));
  }

  Widget _row(BuildContext context, LedgerInvitation item) {
    final email = {'email': item.email};
    final about = {
      'role': ledgerRoleName(item.role),
      'when': item.pending
          ? untilWords(item.expiresAt)
          : whenWords(item.expiresAt),
    };
    Widget button(String label, String spoken, VoidCallback onTap) => Semantics(
      label: spoken,
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      child: ApButton.outline(label: label, onPressed: onTap),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingRow(
          name: item.email,
          hint: trKey(
            item.declined
                ? 'uiLedgersInviteRefused'
                : item.expired
                ? 'uiLedgersInviteExpired'
                : 'uiLedgersExpires',
            about,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Wrap(
            spacing: 8,
            children: [
              if (item.pending) ...[
                button(
                  trKey('uiLedgersRemind'),
                  trKey('uiLedgersRemindName', email),
                  () => _remind(context, item),
                ),
                button(
                  trKey('uiLedgersRevoke'),
                  trKey('uiLedgersRevokeName', email),
                  () => _revoke(context, item),
                ),
              ] else
                button(
                  trKey('uiLedgersInviteAgain'),
                  trKey('uiLedgersInviteAgainName', email),
                  () => onInviteAgain(item),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = feed.data ?? const <LedgerInvitation>[];
    return SettingGroup(
      title: trKey('uiLedgersPending'),
      hint: items.isEmpty ? null : trKey('uiLedgersPendingHint'),
      rows: [
        for (final item in items.where((item) => item.pending))
          _row(context, item),
        for (final item in items.where((item) => !item.pending))
          _row(context, item),
      ],
      foot: [
        if (feed.error != null)
          UnreadNotice(trKey('uiLedgersPendingUnread'), onRetry: feed.load)
        else if (feed.data == null)
          const SettingBones()
        else if (items.isEmpty)
          Text(
            trKey('uiLedgersPendingNone'),
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
      ],
    );
  }
}

/// 誰在什麼時候做了什麼。
class LedgerLog extends StatefulWidget {
  const LedgerLog({super.key, required this.feed, required this.members});

  final Feed<List<LedgerLogEntry>> feed;
  final List<LedgerMember> members;

  @override
  State<LedgerLog> createState() => _LedgerLogState();
}

class _LedgerLogState extends State<LedgerLog>
    with AutomaticKeepAliveClientMixin {
  static const _first = 5;
  bool _all = false;

  /// 展開後捲過去再回來，還是展開的。
  @override
  bool get wantKeepAlive => _all;

  String _nameOf(String id, String email) =>
      widget.members.where((member) => member.id == id).firstOrNull?.name ??
      (email.isEmpty ? trKey('uiLedgersLogSomeone') : email);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final items = widget.feed.data;
    final some = items != null && items.isNotEmpty;
    return SettingGroup(
      title: trKey('uiLedgersLog'),
      hint: some ? trKey('uiLedgersLogHint', {'count': items.length}) : null,
      rows: [
        if (some)
          for (final item in _all ? items : items.take(_first))
            SettingRow(
              name: tellLedgerLog(item, _nameOf),
              hint: [
                _nameOf(item.actorId, item.actorEmail),
                whenWords(item.createdAt),
              ].join('・'),
              value: !item.failed
                  ? null
                  : trKey(
                      item.denied ? 'uiLedgersLogDenied' : 'uiLedgersLogFailed',
                    ),
              warn: true,
            ),
      ],
      foot: [
        if (widget.feed.error != null)
          UnreadNotice(trKey('uiLedgersLogUnread'), onRetry: widget.feed.load)
        else if (items == null)
          const SettingBones(count: 2)
        else if (!some)
          Text(
            trKey('uiLedgersLogNone'),
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
        if (some && items.length > _first)
          FootLink(
            label: _all
                ? trKey('uiSettingsShowLess')
                : trKey('uiSettingsShowAll', {'count': items.length}),
            onPressed: () {
              setState(() => _all = !_all);
              updateKeepAlive();
            },
          ),
      ],
    );
  }
}
