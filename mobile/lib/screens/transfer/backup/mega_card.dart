import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../api/backup_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanFact, PlanFailed, PlanStale;
import '../../settings/settings_feed.dart';
import '../../settings/settings_parts.dart';
import 'backup_form.dart';
import 'backup_watch.dart';
import 'mega_page.dart';
import 'passphrase_page.dart';

/// 雲端備份 MEGA S4。管理員看得到狀態，上傳和改設定只有超級管理員可以。
class MegaCard extends StatefulWidget {
  const MegaCard({
    super.key,
    required this.canChange,
    this.onBackedUp,
    this.again,
  });

  final bool canChange;
  final VoidCallback? onBackedUp;

  /// 響了就馬上重讀，下拉更新時用。
  final Listenable? again;

  @override
  State<MegaCard> createState() => _MegaCardState();
}

class _MegaCardState extends State<MegaCard> with AskEveryTen<MegaCard> {
  final _watch = BackupWatch.cloud;
  late final _feed = Feed(ApiClient.instance.megaStatus);
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    widget.again?.addListener(_feed.load);
    unawaited(_feed.load());
  }

  @override
  void dispose() {
    widget.again?.removeListener(_feed.load);
    _feed.dispose();
    super.dispose();
  }

  @override
  void refresh() {
    if (widget.canChange) unawaited(_check());
  }

  Future<void> _check() async {
    final waited = _watch.waiting;
    await _watch.check();
    if (mounted && waited && _watch.outcome != null) widget.onBackedUp?.call();
  }

  Future<void> _upload() async {
    _watch.dismiss();
    setState(() => _saved = false);
    if (!await PassphrasePage.open(context, cloud: true) || !mounted) return;
    widget.onBackedUp?.call();
    refresh();
  }

  Future<void> _configure() async {
    _watch.dismiss();
    setState(() => _saved = false);
    final saved = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => MegaPage(feed: _feed)));
    if (mounted && saved == true) setState(() => _saved = true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_feed, _watch]),
    builder: (context, _) {
      final data = _feed.data;
      final outcome = widget.canChange ? _watch.outcome : null;
      return SettingGroup(
        title: trKey('featuresDataTransferMegaTitle'),
        hint: trKey('uiTransferMegaHint'),
        foot: [
          if (data == null)
            _feed.error == null
                ? const SettingBones(count: 3)
                : PlanFailed(error: _feed.error, onRetry: _feed.load)
          else ...[
            if (_feed.error != null)
              PlanStale(
                error: _feed.error,
                at: _feed.savedAt,
                onRetry: _feed.loading ? null : _feed.load,
              ),
            ..._facts(data),
            if (widget.canChange && _watch.busy)
              SettingNotice(
                trKey(
                  _watch.sending
                      ? 'uiTransferPassphraseCloudWorking'
                      : 'uiTransferMegaUnsure',
                ),
                live: true,
              ),
            if (outcome != null)
              SettingNotice(outcome.text, kind: outcome.kind, live: true),
            if (_saved)
              SettingNotice(
                trKey('uiTransferMegaSaved'),
                kind: NoticeKind.good,
                live: true,
              ),
            if (widget.canChange)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ApButton.outline(
                    label: trKey('uiTransferMegaUpload'),
                    icon: ApIcons.cloudUpload,
                    onPressed: data['configured'] == true && !_watch.sending
                        ? _upload
                        : null,
                  ),
                  ApButton.text(
                    label: trKey('featuresDataTransferMegaConfigure'),
                    onPressed: _configure,
                  ),
                ],
              )
            else
              Text(
                trKey('uiTransferMegaReadOnly'),
                style: ApType.sub.copyWith(color: context.ap.text2),
              ),
          ],
        ],
      );
    },
  );

  List<Widget> _facts(Map<String, dynamic> data) {
    // 這裡名稱和內容左右分開，不用冒號。
    String name(String text) => text.replaceAll('：', '');
    final missing = data['missing'] as List? ?? const [];
    final bucket = '${data['bucket'] ?? ''}';
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlanFact(
            name(trKey('featuresDataTransferMegaState')),
            Text(
              trKey(
                data['configured'] == true
                    ? 'featuresDataTransferMegaConfigured'
                    : 'featuresDataTransferMegaNotConfigured',
              ),
            ),
          ),
          PlanFact(
            name(trKey('featuresDataTransferMegaBucket')),
            Text(bucket.isEmpty ? trKey('uiTransferMegaUnset') : bucket),
          ),
          PlanFact('Region', Text(megaRegion(data))),
          PlanFact('Prefix', Text(megaPrefix(data))),
          PlanFact('Endpoint', Text(megaEndpoint(data))),
        ],
      ),
      if (missing.isNotEmpty)
        SettingNotice(
          trKey('uiTransferMegaMissing', {'count': missing.length}),
        ),
    ];
  }
}
