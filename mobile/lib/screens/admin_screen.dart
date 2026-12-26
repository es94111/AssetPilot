import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../ui/ui.dart';
import 'admin/admin_attention.dart';
import 'admin/admin_data.dart';
import 'admin/admin_words.dart';
import 'admin/ai_section.dart';
import 'admin/audit_section.dart';
import 'admin/backup_section.dart';
import 'admin/certs_section.dart';
import 'admin/email_section.dart';
import 'admin/keys_section.dart';
import 'admin/logins_section.dart';
import 'admin/photos_section.dart';
import 'admin/push_section.dart';
import 'admin/reports_section.dart';
import 'admin/signup_section.dart';
import 'admin/stocks_section.dart';
import 'admin/time_section.dart';
import 'admin/users_section.dart';
import 'plan/plan_widgets.dart' show PlanFailed;
import 'settings/settings_feed.dart';
import 'settings/settings_parts.dart';
import 'settings/settings_words.dart';

/// 管理後台的首頁：先說有沒有事要處理，再列出每一區目前的值。僅管理員可進入，
/// [canWrite] 是超級管理員。
class AdminScreen extends StatefulWidget {
  final bool canWrite;

  const AdminScreen({super.key, required this.canWrite});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  late final _feeds = AdminFeeds(canWrite: widget.canWrite);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _feeds.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll(_feeds.all);

  Future<void> _open(AdminSection section) async {
    final canWrite = widget.canWrite;
    final page = switch (section) {
      AdminSection.users => UsersSection(canWrite: canWrite),
      AdminSection.signup => SignupSection(canWrite: canWrite),
      AdminSection.logins => LoginsSection(canWrite: canWrite),
      AdminSection.stocks => StocksSection(canWrite: canWrite),
      AdminSection.photos => PhotosSection(canWrite: canWrite),
      AdminSection.time => TimeSection(canWrite: canWrite),
      AdminSection.email => EmailSection(canWrite: canWrite),
      AdminSection.push => PushSection(canWrite: canWrite),
      AdminSection.reports => ReportsSection(canWrite: canWrite),
      AdminSection.ai => AiSection(canWrite: canWrite),
      AdminSection.backup => BackupSection(canWrite: canWrite),
      AdminSection.audit => AuditSection(canWrite: canWrite),
      AdminSection.keys => KeysSection(canWrite: canWrite),
      AdminSection.certs => CertsSection(canWrite: canWrite),
    };
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    // 在裡面改過的，首頁的值要跟著變。
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiShellTabsAdmin'),
    body: ListenableBuilder(
      listenable: Listenable.merge(_feeds.all),
      builder: (context, _) {
        if (_feeds.refused) {
          return SettingsBody(
            onRefresh: _load,
            first: [PlanFailed(error: _feeds.settings.error, onRetry: _load)],
          );
        }
        final groups = [
          for (final (title, sections) in sectionGroups())
            SettingGroup(
              title: title,
              dividerInset: 68,
              rows: [for (final section in sections) _row(section)],
            ),
        ];
        return SettingsBody(
          onRefresh: _load,
          first: [
            _Status(feeds: _feeds, onReload: _load, onOpen: _open),
            ...groups.take(2),
          ],
          second: [...groups.skip(2)],
        );
      },
    ),
  );

  Widget _row(AdminSection section) => SettingRow(
    key: ValueKey('admin-${section.id}'),
    leading: ApIconBadge(icon: sectionIcon(section)),
    name: sectionName(section),
    // 和網頁的手機版相同，第二行放目前的值，說明在點進去之後。
    hint: _feeds.value(section) ?? trKey('commonLoading'),
    onTap: () => _open(section),
  );
}

/// 最上面那張卡：都正常、有幾件事要處理，或還不能確定。
class _Status extends StatelessWidget {
  const _Status({
    required this.feeds,
    required this.onReload,
    required this.onOpen,
  });

  final AdminFeeds feeds;
  final VoidCallback onReload;
  final ValueChanged<AdminSection> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final now = feeds.now.millisecondsSinceEpoch;
    final items = adminTodos(feeds.snapshot, now);
    final count = items.where((item) => item.tone != AdminTone.busy).length;
    // 還有沒讀到的就不能說都正常。
    final (icon, ink, title, hint) = count > 0
        ? (
            ApIcons.triangleAlert,
            p.warn,
            trKey(
              feeds.canWrite ? 'uiAdminStatusTodo' : 'uiAdminStatusTodoViewer',
              {'count': count},
            ),
            trKey('uiAdminStatusChecked', {'time': whenWords(now)}),
          )
        : feeds.waiting
        ? (
            ApIcons.loaderCircle,
            p.text2,
            trKey('uiAdminStatusChecking'),
            trKey('uiAdminStatusCheckingHint'),
          )
        : feeds.failed > 0
        ? (
            ApIcons.circleQuestionMark,
            p.text2,
            trKey('uiAdminStatusUnknown'),
            // 一項都沒讀到時沒有檢查的時間可以寫。
            now == 0
                ? trKey('uiCoreErrorHint')
                : trKey('uiAdminStatusChecked', {'time': whenWords(now)}),
          )
        : (
            ApIcons.circleCheck,
            p.income,
            trKey('uiAdminStatusFine'),
            trKey('uiAdminStatusFineHint', {'time': whenWords(now)}),
          );
    return ApCard(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Icon(icon, size: 32, color: ink),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    container: true,
                    liveRegion: !feeds.refreshing,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(title, style: ApType.title),
                        ),
                        Text(hint, style: ApType.body.copyWith(color: p.text2)),
                      ],
                    ),
                  ),
                ),
                ApIconButton(
                  icon: ApIcons.refreshCw,
                  label: trKey('uiAdminStatusAgain'),
                  color: p.text2,
                  onPressed: feeds.refreshing ? null : onReload,
                ),
              ],
            ),
          ),
          for (final item in items) ...[
            Divider(height: 1, color: p.line, indent: 16, endIndent: 16),
            _todo(context, item),
          ],
          if (feeds.failed > 0 || !feeds.canWrite)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (feeds.failed > 0)
                    SettingNotice(
                      trKey(
                        feeds.offline
                            ? 'uiAdminStatusOffline'
                            : 'uiAdminStatusPartly',
                        {'count': feeds.failed},
                      ),
                    ),
                  if (!feeds.canWrite) ...[
                    SettingNotice(
                      trKey('uiAdminReadOnly'),
                      kind: NoticeKind.info,
                    ),
                    Text(
                      trKey('uiAdminStatusNoBackupView'),
                      style: ApType.sub.copyWith(color: p.text2),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _todo(BuildContext context, AdminTodo item) {
    final p = context.ap;
    final words = todoWords(item);
    return SettingRow(
      leading: ApIconBadge(
        icon: switch (item.tone) {
          AdminTone.bad => ApIcons.circleAlert,
          AdminTone.warn => ApIcons.triangleAlert,
          AdminTone.setup => ApIcons.wrench,
          AdminTone.busy => ApIcons.loaderCircle,
        },
        color: switch (item.tone) {
          AdminTone.bad => p.danger,
          AdminTone.warn => p.warn,
          _ => p.text2,
        },
      ),
      name: words.title,
      hint: words.hint,
      onTap: () => onOpen(item.section),
    );
  }
}
