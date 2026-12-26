import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/transfer_api.dart' show ImportProgress;
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_changes.dart';
import '../../ledger_pages.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../../ui/ui.dart';
import '../ledger_title.dart';
import '../plan/plan_widgets.dart' show PlanFailed;
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import 'bundle_job.dart';
import 'bundle_panel.dart';
import 'export_model.dart';
import 'export_panel.dart';
import 'import_draft.dart';
import 'import_job.dart';
import 'import_panel.dart';
import 'site_backup.dart';
import 'tracked_job.dart';
import 'transfer_parts.dart';

/// 匯入匯出、個人資料包；管理員另外有整站與雲端備份。
class TransferScreen extends StatefulWidget {
  const TransferScreen({super.key, this.ledgerId});

  /// 只匯出這一本，不管現在用的是哪一本。刪除共用帳本以前用，才不會匯出到別本。
  final String? ledgerId;

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen>
    with WidgetsBindingObserver {
  final _api = ApiClient.instance;
  final _job = ImportJob.instance;
  final _exports = ExportModel();
  late final _bundle = BundleDownload(ledgerId: widget.ledgerId);
  late final _me = Feed(_api.me);
  late ImportDraft _draft;
  ImportWatch? _watch;
  final _running = ValueNotifier<ImportProgress?>(null);
  bool _switched = false, _wasBusy = false;

  bool get _single => widget.ledgerId != null;
  String? get _user => _me.data == null ? null : '${_me.data!['id']}';

  @override
  void initState() {
    super.initState();
    if (_single) return;
    _job.dropOthers();
    BundleJob.instance.dropOthers();
    _draft = _draftNow();
    _wasBusy = _job.busy;
    _follow();
    _job.addListener(_onJob);
    _api.activeLedgerChanges.addListener(_onLedger);
    ledgerRevision.addListener(_onRevision);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
    unawaited(_api.refreshLedgerRole());
  }

  @override
  void dispose() {
    if (!_single) {
      _job.removeListener(_onJob);
      _api.activeLedgerChanges.removeListener(_onLedger);
      ledgerRevision.removeListener(_onRevision);
      WidgetsBinding.instance.removeObserver(this);
      _watch?.dispose();
      // 看過的結果收起來。還在做的、還不確定的留著，回來時才看得到。
      for (final TrackedJob job in [_job, BundleJob.instance]) {
        if (!job.busy && job.phase != JobPhase.unknown) {
          scheduleMicrotask(job.clear);
        }
      }
    }
    _running.dispose();
    _exports.dispose();
    _bundle.dispose();
    _me.dispose();
    super.dispose();
  }

  /// 目前這本帳的檔案。剛送出的那一份還在的話接著用。
  ImportDraft _draftNow() {
    final held = _job.draft, ledgerId = _api.activeLedgerId;
    return held != null && isSameLedger(held.ledgerId, ledgerId)
        ? held
        : ImportDraft(ledgerId);
  }

  Future<void> _load() async {
    await _me.load();
    final user = _user;
    if (!mounted || user == null) return;
    // 上次送出後 App 就關掉了，接著查結果。
    unawaited(_job.resume(user));
    unawaited(BundleJob.instance.resume(user));
  }

  Future<void> _refresh() => [
    _load(),
    _api.refreshLedgerRole(),
    if (_draft.picked != null && !_job.busy) _draft.count(),
  ].wait;

  /// 看著進行中的匯入：自己剛送出的，或這本帳在別處送出的。
  void _follow() {
    _watch?.dispose();
    final sending = _job.busy;
    final order = _job.order;
    final watch = _watch = ImportWatch(
      sending && order != null ? order.ledgerId : _draft.ledgerId,
      sending: sending,
    );
    _running.value = null;
    watch.addListener(() => _running.value = watch.value);
  }

  void _onJob() {
    if (_job.busy == _wasBusy) return;
    _wasBusy = _job.busy;
    _follow();
    setState(() {});
  }

  void _onLedger() {
    if (isSameLedger(_draft.ledgerId, _api.activeLedgerId)) return;
    setState(() {
      // 已經送出的不算，它會照原本的帳本做完。
      _switched = _draft.picked != null && _job.draft != _draft;
      _draft = _draftNow();
    });
    if (!_job.busy) _follow();
  }

  void _onRevision() {
    if (_draft.picked != null && !_job.busy) unawaited(_draft.count());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_job.busy) _follow();
  }

  Widget _import(bool readOnly) => readOnly
      ? SettingNotice(
          '${trKey('uiTransferViewerTitle')}\n${trKey('uiTransferViewerHint')}',
          kind: NoticeKind.info,
        )
      : ImportPanel(
          draft: _draft,
          running: _running,
          switched: _switched && _draft.picked == null,
          onSend: () => unawaited(_job.send(_draft, user: _user)),
        );

  @override
  Widget build(BuildContext context) {
    if (widget.ledgerId case final ledgerId?) return _onlyExport(ledgerId);
    return ApScaffold(
      titleWidget: LedgerTitle(
        canSwitch: !_job.busy,
        child: Semantics(
          header: true,
          namesRoute: true,
          child: Text(
            trKey('uiShellTabsTransfer'),
            style: ApType.section.copyWith(color: context.ap.text),
          ),
        ),
      ),
      actions: const [ApHideAmountsButton()],
      body: ListenableBuilder(
        listenable: Listenable.merge([
          _me,
          _api.activeLedgerReadOnlyChanges,
          _api.activeLedgerChanges,
        ]),
        builder: (context, _) {
          final me = _me.data;
          final admin = me?['isAdmin'] == true;
          return SettingsBody(
            onRefresh: _refresh,
            first: [_import(_api.activeLedgerReadOnly)],
            second: [
              ExportPanel(model: _exports, ledgerId: _api.activeLedgerId),
              BundlePanel(download: _bundle, user: _user),
              // 個人的匯入匯出不受影響，只有管理員區塊要等權限確認。
              if (me == null && _me.error != null)
                PlanFailed(error: _me.error, onRetry: _load),
              if (admin) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                  child: PartTitle(trKey('uiTransferAdminTitle')),
                ),
                SiteBackup(canChange: me?['isSuperAdmin'] == true),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _onlyExport(String ledgerId) => KeepOpen(
    child: ApScaffold(
      title: trKey('uiShellTabsTransfer'),
      body: SettingsBody(
        first: [
          LedgerName(
            ledgerId: ledgerId,
            builder: (_, name) => SettingNotice(
              trKey('uiAppTransferOnlyLedger', {
                'ledger': name ?? trKey('uiAppLedgerShared'),
              }),
              kind: NoticeKind.info,
            ),
          ),
          LedgerBundlePanel(download: _bundle),
        ],
        second: [ExportPanel(model: _exports, ledgerId: ledgerId)],
      ),
    ),
  );
}
