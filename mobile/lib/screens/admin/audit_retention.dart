import 'package:material_ui/material_ui.dart';

import '../../api/admin_security_api.dart';
import '../../api_client.dart';
import '../../format.dart' show intFmt;
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart' show AddRefusal;
import '../plan/plan_save.dart' show planUncertain;
import '../plan/plan_source.dart' show planOffline;
import '../plan/plan_widgets.dart' show PlanColumn;
import '../settings/confirm_dialog.dart';
import '../settings/settings_act.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart' show adminMs;
import 'admin_parts.dart';
import 'audit_rows.dart' show auditRetentions;
import 'security_parts.dart';

/// 保留多久的設定，和還沒存的修改。放在頁面上，離開前才知道要不要問。
class Retention {
  final days = Feed<String>(ApiClient.instance.adminAuditRetention);
  final act = Act();
  final draft = ValueNotifier<String?>(null);

  /// 上一次清除的結果。
  final purged = ValueNotifier('');

  Listenable get changes => Listenable.merge([days, act, draft, purged]);
  bool get dirty => draft.value != null && draft.value != days.data;

  void dispose() {
    days.dispose();
    act.dispose();
    draft.dispose();
    purged.dispose();
  }
}

class RetentionCard extends StatelessWidget {
  const RetentionCard(
    this.from, {
    super.key,
    required this.canWrite,
    required this.onPurged,
  });

  final Retention from;
  final bool canWrite;

  /// 清除之後，或不確定有沒有清除時，紀錄要重讀。
  final VoidCallback onPurged;

  static String _name(String days) => days == 'forever'
      ? trKey('uiAdminAuditForever')
      : trKey('uiAdminAuditDays', {'days': days});

  Future<void> _save(BuildContext context) async {
    final wanted = from.draft.value!;
    final done = await from.act.run(
      () async => from.days.put(
        await withIdentity(
          context,
          () => ApiClient.instance.adminSetAuditRetention(wanted),
        ),
      ),
      unsure: trKey('uiAdminActUnsure'),
      onUnsure: from.days.load,
    );
    if (!done || !context.mounted) return;
    from.draft.value = null;
    apHaptic(ApHaptic.saved);
    apToast(context, trKey('uiAdminActSaved'));
  }

  /// 伺服器照它現在的保留時間刪。別人剛改過的話，會刪掉和視窗上寫的不一樣的紀錄，要停下來。
  Future<void> _sameDays(String days) async {
    final String now;
    try {
      now = await ApiClient.instance.adminAuditRetention();
    } catch (error) {
      if (!planUncertain(error)) rethrow;
      // 還沒有送出，確定什麼都沒刪。
      throw AddRefusal(
        trKey(planOffline(error) ? 'uiSettingsOffline' : 'uiAddServerBusy'),
      );
    }
    if (now == days) return;
    from.days.put(now);
    throw AddRefusal(trKey('uiAdminAuditPurgeChanged', {'keep': _name(now)}));
  }

  Future<void> _purge(BuildContext context, String days) async {
    from.act.clear();
    from.purged.value = '';
    var result = '';
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiAdminAuditPurgeAsk'),
        name: trKey('uiPlanNoUndo'),
        effects: [
          trKey('uiAdminAuditPurgeWhat', {'days': days}),
          trKey('uiAdminAuditPurgeSafe'),
          trKey('uiAdminAuditPurgeTrace'),
        ],
        action: trKey('uiAdminAuditPurge'),
        run: () async {
          await _sameDays(days);
          if (!context.mounted) return;
          final reply = await withIdentity(
            context,
            ApiClient.instance.adminPurgeAudit,
          );
          final cutoff = adminMs(reply['cutoff']);
          final count = {'count': intFmt(reply['deleted'] as num)};
          result = cutoff == 0
              ? trKey('uiAdminAuditPurgedNone', count)
              : trKey('uiAdminAuditPurged', {
                  ...count,
                  'time': exactWords(cutoff),
                });
        },
        unsure: trKey('uiAdminActUnsure'),
        onUnsure: onPurged,
      ),
    );
    if (!done || !context.mounted) return;
    from.purged.value = result;
    onPurged();
  }

  @override
  Widget build(BuildContext context) => PlanColumn(
    feedCards(
      from.days,
      (days) => [
        SettingGroup(
          title: trKey('uiAdminAuditKeep'),
          hint: trKey('uiAdminAuditKeepHint'),
          foot: canWrite
              ? _edit(context, days)
              : [
                  ValueList([(trKey('uiAdminAuditKeepFor'), _name(days))]),
                ],
        ),
      ],
    ),
  );

  List<Widget> _edit(BuildContext context, String days) {
    final busy = from.act.busy, dirty = from.dirty;
    final forever = days == 'forever';
    return [
      ApSelect<String>(
        label: trKey('uiAdminAuditKeepFor'),
        value: from.draft.value ?? days,
        options: [
          for (final value in auditRetentions) ApOption(value, _name(value)),
        ],
        onChanged: busy
            ? null
            : (value) {
                from.act.clear();
                from.draft.value = value;
              },
      ),
      SaveRow(
        act: from.act,
        dirty: dirty,
        onSave: () => _save(context),
        onReset: () {
          from.act.clear();
          from.draft.value = null;
        },
      ),
      DangerRow(
        title: trKey('uiAdminAuditPurge'),
        hint: forever
            ? trKey('uiAdminAuditPurgeForever')
            : dirty
            ? trKey('uiAdminAuditPurgeUnsaved')
            : trKey('uiAdminAuditPurgeHint', {'days': days}),
        button: !forever,
        onPressed: dirty || busy ? null : () => _purge(context, days),
      ),
      if (from.purged.value.isNotEmpty)
        SettingNotice(from.purged.value, kind: NoticeKind.good, live: true),
    ];
  }
}
