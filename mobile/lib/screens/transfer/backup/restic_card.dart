import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../api/backup_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../../add/plain_error.dart' show plainError;
import '../../plan/plan_widgets.dart' show PlanFact;
import '../../settings/settings_feed.dart';
import '../../settings/settings_parts.dart';
import 'backup_form.dart';
import 'backup_watch.dart' show BackupOutcome, BackupWatch;
import 'backup_words.dart';
import 'restic_page.dart';

/// Restic 定期備份的狀態，只有超級管理員看得到。每十秒更新一次。
class ResticCard extends StatefulWidget {
  const ResticCard({super.key, this.again});

  /// 響了就馬上重讀，下拉更新時用。
  final Listenable? again;

  @override
  State<ResticCard> createState() => _ResticCardState();
}

class _ResticCardState extends State<ResticCard> with AskEveryTen<ResticCard> {
  late final _feed = Feed(ApiClient.instance.resticStatus);
  bool _starting = false;
  BackupOutcome? _said;

  @override
  void initState() {
    super.initState();
    widget.again?.addListener(refresh);
  }

  @override
  void dispose() {
    widget.again?.removeListener(refresh);
    _feed.dispose();
    super.dispose();
  }

  /// 還在路上時不再問，才不會越排越多。正在還原時也不問：還原後登入可能失效，
  /// 這裡先被拒絕的話會直接回到登入頁，來不及說還原好了。
  @override
  void refresh() {
    if (BackupWatch.restore.sending || BackupWatch.restore.asking) return;
    if (!_feed.loading && !_starting) unawaited(_feed.load());
  }

  void _say(NoticeKind kind, String text) {
    if (mounted) {
      setState(() => _said = (kind: kind, text: text, signIn: false));
    }
  }

  Future<void> _start() async {
    if (_starting) return;
    final before = (_feed.data?['lastRun'] as Map?)?['id'];
    setState(() {
      _starting = true;
      _said = null;
    });
    try {
      await ApiClient.instance.startResticBackup();
      _say(NoticeKind.good, trKey('featuresDataTransferResticEnqueued'));
      await _feed.load();
    } catch (error) {
      await _feed.load();
      final last = _feed.data?['lastRun'] as Map?;
      if (!backupUnsure(error)) {
        _say(
          NoticeKind.bad,
          backupError(error, trKey('featuresDataTransferResticRequestFailed')),
        );
      } else if (_feed.error == null &&
          last != null &&
          last['id'] != before &&
          last['source'] == 'manual') {
        _say(NoticeKind.good, trKey('featuresDataTransferResticEnqueued'));
      } else {
        _say(NoticeKind.warn, trKey('uiTransferResticStartUnsure'));
      }
    }
    if (mounted) setState(() => _starting = false);
  }

  Future<void> _edit() async {
    setState(() => _said = null);
    final saved = await openOver<Map<String, dynamic>>(
      context,
      ResticPage(status: _feed.data!),
    );
    if (!mounted) return;
    if (saved == null) return refresh();
    _feed.put(saved);
    _say(NoticeKind.good, trKey('featuresDataTransferResticSaved'));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _feed,
    builder: (context, _) {
      final data = _feed.data;
      final said = _said;
      return SettingGroup(
        title: trKey('featuresDataTransferResticTitle'),
        hint: trKey('uiTransferResticHint'),
        foot: [
          if (_feed.error case final error?)
            SettingNotice(switch (error) {
              ApiException(serverOld: true) => plainError(error),
              ApiException(statusCode: 403) => trKey('uiAppPlanDeniedBody'),
              _ => trKey(
                data == null
                    ? 'uiTransferResticLoadFailed'
                    : 'uiTransferResticStale',
              ),
            }, kind: NoticeKind.bad),
          if (_feed.waiting) const SettingBones(count: 3),
          if (data != null) ..._status(data),
          if (said != null)
            SettingNotice(said.text, kind: said.kind, live: true),
          if (data != null)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ApButton.outline(
                  label: trKey('uiAppBackupEditRestic'),
                  onPressed: _starting ? null : _edit,
                ),
                ApButton.text(
                  label: trKey('featuresDataTransferResticStart'),
                  busy: _starting,
                  onPressed: data['configured'] == true && !_working(data)
                      ? _start
                      : null,
                ),
              ],
            ),
        ],
      );
    },
  );

  static bool _working(Map<String, dynamic> data) => const {
    'queued',
    'running',
  }.contains((data['lastRun'] as Map?)?['status']);

  List<Widget> _status(Map<String, dynamic> data) {
    final configured = data['configured'] == true;
    final settings = data['settings'] as Map;
    final last = data['lastRun'] as Map?, good = data['lastSuccess'] as Map?;
    final snapshot = '${good?['snapshotId'] ?? ''}';
    final gaps = good?['knownGaps'] as num? ?? 0;
    return [
      if (!configured)
        SettingNotice(trKey('uiTransferResticNotReady'), kind: NoticeKind.info),
      if (last != null && last['status'] == 'failed')
        SettingNotice(
          [
            trKey('uiAdminBackupFailed', {
              'time': taipeiWords(last['finishedAt'] ?? last['requestedAt']),
            }),
            if (last['errorCode'] case final code?) resticErrorWords(code),
          ].join(),
          kind: NoticeKind.bad,
          live: true,
        ),
      if (gaps > 0)
        SettingNotice(
          trKey('featuresDataTransferResticKnownGaps', {'count': gaps}),
        ),
      if (last?['maintenanceError'] == true)
        SettingNotice(trKey('featuresDataTransferResticMaintenanceFailed')),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlanFact(
            trKey('uiAdminBackupState'),
            Text(
              !configured
                  ? trKey('uiAdminValueUnset')
                  : settings['enabled'] == true
                  ? trKey('uiAdminBackupEvery', {
                      'hours': settings['intervalHours'],
                    })
                  : trKey('uiAdminBackupAutoOff'),
            ),
          ),
          PlanFact(
            trKey('featuresDataTransferResticLastResult'),
            Text(resticRunWords(last?['status'])),
          ),
          PlanFact(
            trKey('featuresDataTransferResticLastSuccess'),
            Text(
              [
                taipeiWords(good?['finishedAt']),
                if (snapshot.isNotEmpty)
                  snapshot.substring(0, snapshot.length.clamp(0, 12)),
              ].join('　'),
            ),
          ),
          PlanFact(
            trKey('featuresDataTransferResticNextRun'),
            Text(taipeiWords(data['nextRunAt'])),
          ),
          PlanFact(
            trKey('uiAdminBackupKeep'),
            Text(
              trKey('uiAdminBackupKeepValue', {
                'days': settings['retentionDays'],
                'count': settings['minimumSnapshots'],
              }),
            ),
          ),
          // 舊的伺服器沒有這一項。
          if (configured && data['secretsSealed'] is bool)
            PlanFact(
              trKey('uiAdminBackupSecrets'),
              Text(
                trKey(
                  data['secretsSealed'] == true
                      ? 'uiAdminBackupSealed'
                      : 'uiAdminBackupUnsealed',
                ),
              ),
            ),
        ],
      ),
      if (_working(data))
        Semantics(
          liveRegion: true,
          child: Text(
            trKey(
              last?['status'] == 'running'
                  ? 'uiTransferResticRunning'
                  : 'uiTransferResticQueued',
            ),
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
        ),
    ];
  }
}
