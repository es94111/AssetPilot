import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/admin_security_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../offline/connectivity_service.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanColumn;
import '../settings/settings_act.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart' show Json, adminMs, adminPurposes, adminRows;
import 'admin_parts.dart';
import 'key_plan.dart';
import 'key_row.dart';
import 'key_settings.dart';
import 'key_words.dart';
import 'security_parts.dart';

/// 三種金鑰目前的狀態、輪替停在哪一步，以及自動輪替的設定。
///
/// 進度都以伺服器說的為準，每 30 秒和回到 App 時重讀，離開再回來也看得到現在的樣子。
class KeysSection extends StatefulWidget {
  const KeysSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<KeysSection> createState() => _KeysSectionState();
}

class _KeysSectionState extends State<KeysSection> {
  final _status = Feed<Json>(ApiClient.instance.adminKeys);
  final _save = Act();
  final _draft = ValueNotifier(const KeyDraft());
  late final Timer _timer;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    unawaited(_status.load());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
    _life = AppLifecycleListener(onResume: _refresh);
  }

  @override
  void dispose() {
    _timer.cancel();
    _life.dispose();
    _status.dispose();
    _save.dispose();
    _draft.dispose();
    super.dispose();
  }

  void _refresh() {
    // 正在存時不讀，讀到的會是存好以前的內容。
    if (_status.loading || _save.busy || !ConnectivityService.instance.online) {
      return;
    }
    unawaited(_status.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_status, _save, _draft]),
    builder: (context, _) {
      final now = _status.data;
      final broken = '${now?['keyringErrorCode'] ?? ''}'.isNotEmpty;
      final ready = now != null && (now['keyringEnabled'] == true || broken);
      return SectionPage(
        title: trKey('uiAdminSectionsKeys'),
        about: trKey('uiAdminAboutKeys'),
        canWrite: widget.canWrite,
        onRefresh: _status.load,
        dirty: !_draft.value.isEmpty,
        busy: _save.busy,
        second: [
          // 沒有啟用時，副本和排程都沒有意義，只留上面的說明。
          if (ready) ...[
            _replicas(now),
            if (widget.canWrite)
              KeySettings(status: _status, draft: _draft, act: _save),
          ],
        ],
        // 放在同一欄，上面多一則提示時，下面填到一半的設定才不會跟著重建。
        children: [
          PlanColumn(feedCards(_status, (data) => [_keys(data)])),
        ],
      );
    },
  );

  Widget _keys(Json data) {
    final enabled = data['keyringEnabled'] == true;
    final code = '${data['keyringErrorCode'] ?? ''}';
    return SettingGroup(
      key: const ValueKey('keys'),
      title: trKey('uiAdminKeysNow'),
      hint: trKey('uiAdminKeysNowHint'),
      foot: [
        if (!enabled)
          SettingNotice(
            code.isEmpty ? trKey('uiAdminKeysOff') : keyCodeWords(code),
            kind: code.isEmpty ? NoticeKind.info : NoticeKind.bad,
          ),
        if (enabled || code.isNotEmpty)
          for (final (index, purpose) in adminPurposes.indexed) ...[
            if (index > 0) Divider(height: 1, color: context.ap.line),
            KeyRow(
              key: ValueKey('key-$purpose'),
              purpose: purpose,
              status: _status,
              canWrite: widget.canWrite,
            ),
          ],
        if (!enabled && widget.canWrite) const _HowTo(),
      ],
    );
  }

  Widget _replicas(Json data) {
    final online = data['freshInstanceCount'] as num? ?? 0;
    final expected = data['expectedInstanceCount'] as num? ?? 1;
    final count = {'online': online, 'expected': expected};
    final backup = adminMs(data['backupConfirmedAt']);
    return SettingGroup(
      title: trKey('uiAdminKeysReplicas'),
      hint: trKey('uiAdminKeysReplicasHint'),
      foot: [
        if (online < expected) SettingNotice(trKey('uiAdminKeysFew', count)),
        ValueList([
          (trKey('uiAdminKeysOnline'), trKey('uiAdminKeysOnlineOf', count)),
          for (final item in adminRows(data['instances']))
            (
              trKey('uiAdminKeysReplica', {'id': item['id']}),
              [
                item['online'] != true
                    ? trKey('uiAdminKeysLost')
                    : item['keyringEnabled'] == true
                    ? trKey('uiAdminKeysReady')
                    : trKey('uiAdminKeysNotReady'),
                trKey('uiAdminKeysSeen', {
                  'time': whenWords(adminMs(item['lastSeenAt'])),
                }),
              ].join('・'),
            ),
          (
            trKey('uiAdminKeysBackup'),
            backup == 0
                ? trKey('uiAdminKeysBackupNot')
                : trKey('uiAdminKeysBackupDone', {'time': whenWords(backup)}),
          ),
        ]),
      ],
    );
  }
}

/// 部署的人才需要看的設定名稱，平常收起來。
class _HowTo extends StatelessWidget {
  const _HowTo();

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Fold(
      title: trKey('uiAdminHowTo'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            trKey('uiAdminKeysHowTo'),
            style: ApType.body.copyWith(color: p.text2),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final name in const ['KEYRING_ROOT_KEK', 'KEYRING_ENABLE'])
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.surface2,
                    borderRadius: BorderRadius.circular(ApCorner.tag),
                  ),
                  child: Text(name, style: ApType.sub),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
