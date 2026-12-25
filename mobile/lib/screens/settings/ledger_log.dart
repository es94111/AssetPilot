import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import 'confirm_dialog.dart';
import 'ledger_model.dart';
import 'ledger_sheets.dart';
import 'settings_act.dart';
import 'settings_feed.dart';
import 'settings_parts.dart';
import 'settings_words.dart';

/// 還沒接受的邀請：什麼時候到期、重寄、收回。
class PendingInvitations extends StatelessWidget {
  const PendingInvitations({
    super.key,
    required this.ledgerId,
    required this.feed,
    required this.onChanged,
  });

  final String ledgerId;
  final Feed<List<LedgerInvitation>> feed;
  final VoidCallback onChanged;

  Future<void> _ask(
    BuildContext context,
    Confirmation item,
    String done,
  ) async {
    if (!await askAndRun(context, item)) return;
    onChanged();
    if (context.mounted) apToast(context, done);
  }

  Future<void> _resend(BuildContext context, LedgerInvitation item) => _ask(
    context,
    Confirmation(
      title: trKey('uiLedgersResendTitle'),
      name: item.email,
      detail: ledgerRoleDoes(item.role),
      effects: [trKey('uiLedgersResendNew'), trKey('uiLedgersResendOld')],
      action: trKey('uiLedgersResend'),
      danger: false,
      run: () => sendInvite(ledgerId, item.email, item.role),
      unsure: trKey('uiLedgersInviteUnsure'),
      onUnsure: onChanged,
    ),
    trKey('uiLedgersInviteSent', {'email': item.email}),
  );

  Future<void> _revoke(BuildContext context, LedgerInvitation item) => _ask(
    context,
    Confirmation(
      title: trKey('uiLedgersRevokeTitle'),
      name: item.email,
      effects: [trKey('uiLedgersRevokeEffect'), trKey('uiLedgersRevokeAgain')],
      action: trKey('uiLedgersRevoke'),
      run: () => goneIsDone(
        () => ApiClient.instance.revokeLedgerInvitation(ledgerId, item.id),
      ),
      onUnsure: onChanged,
    ),
    trKey('uiLedgersRevoked'),
  );

  @override
  Widget build(BuildContext context) {
    final items = feed.data;
    Widget button(String label, String spoken, VoidCallback onTap) => Semantics(
      label: spoken,
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      child: ApButton.outline(label: label, onPressed: onTap),
    );
    return SettingGroup(
      title: trKey('uiLedgersPending'),
      hint: items == null || items.isEmpty
          ? null
          : trKey('uiLedgersPendingHint'),
      rows: [
        for (final item in items ?? const <LedgerInvitation>[])
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingRow(
                name: item.email,
                hint: trKey('uiLedgersExpires', {
                  'role': ledgerRoleName(item.role),
                  'when': whenWords(item.expiresAt),
                }),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Wrap(
                  spacing: 8,
                  children: [
                    button(
                      trKey('uiLedgersResend'),
                      trKey('uiLedgersResendName', {'email': item.email}),
                      () => _resend(context, item),
                    ),
                    button(
                      trKey('uiLedgersRevoke'),
                      trKey('uiLedgersRevokeName', {'email': item.email}),
                      () => _revoke(context, item),
                    ),
                  ],
                ),
              ),
            ],
          ),
      ],
      foot: [
        if (feed.error != null)
          UnreadNotice(trKey('uiLedgersPendingUnread'), onRetry: feed.load)
        else if (items == null)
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
