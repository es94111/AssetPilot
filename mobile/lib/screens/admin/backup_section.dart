import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_pages.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanColumn;
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import '../transfer/backup/database_card.dart';
import '../transfer/backup/mega_card.dart';
import '../transfer/backup/restic_card.dart';
import 'admin_attention.dart';
import 'admin_parts.dart';
import 'admin_words.dart';

/// 整站與雲端備份。自動備份放最上面，從「自動備份失敗」進來就看得到原因。
class BackupSection extends StatefulWidget {
  const BackupSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends State<BackupSection> {
  /// 最近一次有人下載整站備份或上傳到 MEGA S4。
  final _manual = Feed<Json>(
    () async => (await ApiClient.instance.adminStatus(
      'data-audit?action=download_backup,mega_s4_backup'
      '&result=success&pageSize=1',
    ) as Map).cast(),
  );

  /// 下拉更新時叫每張卡片重讀。
  final _again = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    unawaited(_manual.load());
  }

  @override
  void dispose() {
    _manual.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _refresh() {
    _again.value++;
    return _manual.load();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.canWrite;
    return KeepOpen(
      child: ApScaffold(
        title: sectionName(AdminSection.backup),
        body: SettingsBody(
          onRefresh: _refresh,
          first: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                trKey('uiAdminAboutBackup'),
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
            ),
            if (on)
              ResticCard(again: _again)
            else ...[
              SettingNotice(
                trKey('uiAdminReadOnlyHere'),
                kind: NoticeKind.info,
              ),
              SettingGroup(
                title: trKey('uiAdminBackupAuto'),
                hint: trKey('uiAdminBackupAutoHint'),
                foot: [
                  SettingNotice(
                    trKey('uiAdminBackupAutoHidden'),
                    kind: NoticeKind.info,
                  ),
                ],
              ),
            ],
          ],
          second: [
            ListenableBuilder(
              listenable: _manual,
              builder: (context, _) =>
                  PlanColumn(feedCards(_manual, (data) => [_last(data)])),
            ),
            if (on) DatabaseCard(onBackedUp: _manual.load),
            MegaCard(canChange: on, again: _again, onBackedUp: _manual.load),
          ],
        ),
      ),
    );
  }

  Widget _last(Json data) {
    final row = (data['data'] as List? ?? const []).firstOrNull as Map?;
    final at = DateTime.tryParse('${row?['timestamp']}');
    return SettingGroup(
      title: trKey('uiAdminBackupManual'),
      hint: trKey('uiAdminBackupManualHint'),
      foot: [
        ValueList([
          (
            trKey('uiAdminBackupLastManual'),
            at == null
                ? trKey('uiAdminBackupNeverManual')
                : '${whenWords(at.millisecondsSinceEpoch)}　'
                      '${trKey(row!['action'] == 'mega_s4_backup' ? 'uiAdminBackupByMega' : 'uiAdminBackupByDownload')}',
          ),
        ]),
      ],
    );
  }
}
