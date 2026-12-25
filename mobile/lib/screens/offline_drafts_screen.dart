import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ledger_changes.dart';
import '../offline/connectivity_service.dart';
import '../offline/draft_groups.dart';
import '../offline/offline_draft_core.dart';
import '../offline/offline_draft_service.dart';
import '../ui/ui.dart';
import 'drafts/draft_cards.dart';
import 'drafts/draft_edit_screen.dart';
import 'drafts/draft_info.dart';
import 'drafts/draft_sections.dart';
import 'drafts/other_ledgers.dart';
import 'transactions/tx_refs.dart';

/// 離線草稿，照要不要使用者處理排：沒有送成功的、等著送出的、只差照片的。
///
/// 恢復連線時不會自己入帳，要使用者按送出。伺服器確認以後才會從這裡消失；
/// 失敗時留著原因，可以改好再送、再試一次或刪除。
///
/// 其他帳本的排在後面，切過去才能送。帳本已經不在的，可以改記到個人帳本。
class OfflineDraftsScreen extends StatefulWidget {
  const OfflineDraftsScreen({super.key});

  @override
  State<OfflineDraftsScreen> createState() => _OfflineDraftsScreenState();
}

class _OfflineDraftsScreenState extends State<OfflineDraftsScreen> {
  final _service = OfflineDraftService.instance;

  /// 自動再試、別的地方送出或登出時，這裡也要跟著變。
  late final _changes = Listenable.merge([_service.changes, ledgerRevision]);

  /// 第一組是目前這本帳本，後面是其他帳本的。
  List<DraftGroup>? _groups;
  List<OfflineDraft>? get _drafts => _groups?.first.drafts;
  List<DraftGroup> get _others => _groups?.skip(1).toList() ?? const [];

  /// 其他帳本的帳戶與分類名稱。
  final _otherRefs = <String, TxRefs>{};
  TxRefs _refs = TxRefs.empty;
  bool _failed = false;

  /// 正在送出的那一筆。
  String? _sending;

  @override
  void initState() {
    super.initState();
    _changes.addListener(_read);
    unawaited(_read().then((_) => _checkLedgers()));
    unawaited(_readNames());
  }

  @override
  void dispose() {
    _changes.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    try {
      final groups = await _service.groups();
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// 有共用帳本的草稿時，問一次那些帳本還在不在。
  Future<void> _checkLedgers() async {
    final api = ApiClient.instance;
    final groups = _groups;
    if (groups == null || !api.isLoggedIn) return;
    if (groups.every((group) => group.personal || group.drafts.isEmpty)) return;
    final active = api.activeLedgerId;
    try {
      final rows = await api.ledgers();
      // 正在用的這本已經不在時，和重新打開 App 一樣回到個人帳本。
      if (await api.resetMissingActiveLedger(active, rows)) {
        await _service.bindLedger(api.activeLedgerId);
      }
    } catch (_) {
      // 問不到就照實說不知道，不說它已經不在。
    }
    for (final group in _others) {
      if (group.gone || group.unsure || !mounted) continue;
      try {
        final refs = await api.inLedger(group.ledgerId, TxRefs.load);
        if (mounted) setState(() => _otherRefs[group.ledgerId] = refs);
      } catch (_) {}
    }
  }

  /// 帳戶與分類的名稱。讀不到時只是少寫幾個字，不影響送出。
  Future<void> _readNames() async {
    try {
      final refs = await TxRefs.load();
      if (mounted) setState(() => _refs = refs);
    } catch (_) {}
  }

  Future<void> _send(List<OfflineDraft> drafts) async {
    if (_sending != null) return;
    if (!ConnectivityService.instance.online) {
      // 沒有網路時送出一定失敗，試太多次還會變成「沒有送成功」。
      apToast(context, trKey('uiAppTxDraftOffline'), kind: ApToastKind.plain);
      return;
    }
    final results = <DraftSubmitResult>[];
    for (final draft in drafts) {
      setState(() => _sending = draft.clientRef);
      results.add(await _service.submit(draft));
      if (!mounted) return;
      // 連不上時後面的也送不出去，留著等下一次。
      if (results.last.outcome == DraftSubmitOutcome.retryLater) break;
    }
    setState(() => _sending = null);
    await _read();
    if (!mounted) return;
    if (drafts.length == 1) return _sayOne(drafts.first, results.first);
    final done = results
        .where((result) => result.isSynced || result.isPostedWithPendingPhotos)
        .length;
    final left = drafts.length - done;
    apToast(
      context,
      draftSummary(results, left: left),
      kind: left > 0 ? ApToastKind.error : ApToastKind.success,
    );
  }

  void _sayOne(OfflineDraft draft, DraftSubmitResult result) {
    final posted = draft.postedTransactionId != null;
    apToast(
      context,
      result.isSynced
          ? trKey(posted ? 'uiAppTxPhotoAdded' : 'offlineDraftsSynced')
          : result.isPostedWithPendingPhotos && !posted
          ? draftSummary([result], left: 0)
          : plainDraftReason(result.message, posted: posted),
      kind: result.isSynced ? ApToastKind.success : ApToastKind.error,
    );
  }

  Future<void> _sendAll(List<OfflineDraft> waiting, int refused) async {
    final confirmed = await apConfirm(
      context,
      title: trKey('offlineDraftsConfirmSubmitAll'),
      message: [
        trKey('uiAppDraftSendNote', {'count': waiting.length}),
        if (refused > 0) trKey('uiAppDraftSendSkip', {'count': refused}),
      ].join('\n'),
      confirmLabel: trKey('offlineDraftsSubmitAll'),
    );
    if (confirmed && mounted) await _send(waiting);
  }

  Future<void> _open(DraftInfo info, bool canSend) async {
    final choice = await showDraft(context, info, canSend: canSend);
    if (!mounted) return;
    switch (choice) {
      case DraftChoice.send:
        await _send([info.draft]);
      case DraftChoice.edit:
        await _edit(info);
      case DraftChoice.delete:
        await _delete(info);
      case DraftChoice.move || DraftChoice.switchLedger || null:
    }
  }

  // ── 其他帳本 ───────────────────────────────────────────────

  Future<void> _openOther(DraftGroup group, DraftInfo info) async {
    final choice = await showDraft(
      context,
      info,
      canSend: false,
      elsewhere: group.gone
          ? info.posted
                ? null
                : DraftChoice.move
          : group.unsure
          ? null
          : DraftChoice.switchLedger,
    );
    if (!mounted) return;
    switch (choice) {
      case DraftChoice.move:
        await _move([info.draft]);
      case DraftChoice.switchLedger:
        await _switchTo(group);
      case DraftChoice.delete:
        await _delete(info);
      case DraftChoice.send || DraftChoice.edit || null:
    }
  }

  Future<void> _switchTo(DraftGroup group) async {
    await ApiClient.instance.setActiveLedgerId(
      group.ledgerId,
      readOnly: group.readOnly,
    );
    await _service.bindLedger(ApiClient.instance.activeLedgerId);
    if (mounted) unawaited(_readNames());
  }

  Future<void> _move(List<OfflineDraft> drafts) async {
    final moved = await _service.moveToPersonal(drafts);
    if (!mounted || moved.isEmpty) return;
    // 只有一筆而且就在個人帳本：直接打開來選帳戶與分類。
    if (moved.length == 1 && ApiClient.instance.isPersonalLedger) {
      await _edit(DraftInfo(moved.single, _refs));
      return;
    }
    apToast(
      context,
      trKey('uiAppDraftMoved', {'count': moved.length}),
      kind: ApToastKind.plain,
    );
  }

  Future<void> _moveAll(DraftGroup group) async {
    final movable = [
      for (final draft in group.drafts)
        if (draft.postedTransactionId == null) draft,
    ];
    final confirmed = await apConfirm(
      context,
      title: trKey('uiAppDraftMoveTitle', {'count': movable.length}),
      message: trKey('uiAppDraftMoveBody'),
      confirmLabel: trKey('uiAppDraftMove'),
    );
    if (confirmed && mounted) await _move(movable);
  }

  Future<void> _deleteAll(DraftGroup group) async {
    final infos = [
      for (final draft in group.drafts) DraftInfo(draft, TxRefs.empty),
    ];
    final posted = infos.where((info) => info.posted).length;
    final lost = infos.where((info) => !info.posted).toList();
    final photos = infos.fold(0, (sum, info) => sum + info.photos);
    final confirmed = await apConfirm(
      context,
      title: trKey('uiAppDraftDeleteTitle', {
        'name': draftPlaceName(group),
        'count': infos.length,
      }),
      message: [
        if (lost.isNotEmpty) ...[
          draftTotals(lost),
          trKey('uiShellUnsentDeleteBody'),
        ],
        if (photos > 0) trKey('uiAppDraftPhotosToo', {'count': photos}),
        if (posted > 0) trKey('uiAppDraftDeletePosted', {'count': posted}),
      ].join('\n'),
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!confirmed) return;
    await _service.discardAll(group.drafts);
    if (!mounted) return;
    apToast(context, trKey('uiAppDraftDeletedN', {'count': infos.length}));
  }

  Future<void> _edit(DraftInfo info) async {
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(DraftEditScreen.route(info.draft));
    await _read();
  }

  Future<void> _delete(DraftInfo info) async {
    final confirmed = await apConfirm(
      context,
      title: trKey(
        info.posted ? 'uiAppTxDraftDropPhotos' : 'uiShellUnsentDeleteTitle',
      ),
      message: [
        info.spoken,
        if (info.posted)
          trKey('offlineDraftsDiscardPostedHint')
        else ...[
          trKey('uiShellUnsentDeleteBody'),
          if (info.photos > 0)
            trKey('uiAppDraftPhotosToo', {'count': info.photos}),
        ],
      ].join('\n'),
      confirmLabel: trKey(info.posted ? 'uiAppTxDraftDiscard' : 'commonDelete'),
      danger: true,
    );
    if (!confirmed) return;
    await _service.discard(info.draft);
    await _read();
    if (!mounted || info.posted) return;
    apToast(context, trKey('uiShellUnsentDeleted'));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: ApiClient.instance.activeLedgerReadOnlyChanges,
    builder: (context, viewer, _) {
      final infos = [
        for (final draft in _drafts ?? const <OfflineDraft>[])
          DraftInfo(draft, _refs),
      ];
      final refused = infos.where((info) => info.refused).toList();
      final posted = infos.where((info) => info.posted).toList();
      final waiting = infos
          .where((info) => !info.refused && !info.posted)
          .toList();
      return ApScaffold(
        title: trKey('offlineDraftsTitle'),
        actions: const [ApHideAmountsButton()],
        bottom: viewer || waiting.isEmpty || _failed
            ? null
            : Center(
                heightFactor: 1,
                child: SizedBox(
                  width: ApLayout.form - 32,
                  child: _sendButton(waiting, refused.length),
                ),
              ),
        body: Builder(
          builder: (context) =>
              _body(context, refused, waiting, posted, viewer),
        ),
      );
    },
  );

  Widget _sendButton(List<DraftInfo> waiting, int refused) => ApButton(
    label: trKey(
      waiting.length == 1 ? 'uiAppTxDraftSend' : 'offlineDraftsSubmitAll',
    ),
    icon: ApIcons.send,
    large: true,
    busy: waiting.any((info) => info.draft.clientRef == _sending),
    onPressed: _sending != null
        ? null
        : waiting.length == 1
        ? () => _send([waiting.first.draft])
        : () => _sendAll([for (final info in waiting) info.draft], refused),
  );

  Widget _body(
    BuildContext context,
    List<DraftInfo> refused,
    List<DraftInfo> waiting,
    List<DraftInfo> posted,
    bool viewer,
  ) {
    if (_failed) return ApErrorState(onRetry: _read);
    if (_drafts == null) return const SizedBox.shrink();
    final others = _others;
    final none = refused.isEmpty && waiting.isEmpty && posted.isEmpty;
    if (none && others.isEmpty) {
      return ApEmptyState(
        title: trKey('offlineDraftsEmpty'),
        message: trKey('uiAppTxDraftEmptyHint'),
      );
    }
    final busy = _sending != null;
    Widget card(DraftInfo info) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DraftCard(
        info: info,
        sending: _sending == info.draft.clientRef,
        busy: busy,
        canSend: !viewer,
        onSend: () => _send([info.draft]),
        onEdit: () => _edit(info),
        onDelete: () => _delete(info),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final side = ((box.maxWidth - ApLayout.form) / 2).clamp(
          0.0,
          double.infinity,
        );
        return ListView(
          padding: EdgeInsets.fromLTRB(
            side + 16,
            4,
            side + 16,
            ApScaffold.bottomPadding(context),
          ),
          children: [
            viewer ? const DraftViewerLine() : const DraftConnectionLine(),
            if (others.isNotEmpty)
              DraftSection(
                title: trKey('uiAppDraftHere', {
                  'name': draftPlaceName(_groups!.first),
                }),
                hint: none ? trKey('uiAppDraftHereNone') : null,
              ),
            if (refused.isNotEmpty) ...[
              DraftSection(
                title: trKey('uiAppDraftRefused', {'count': refused.length}),
                hint: trKey(
                  viewer ? 'uiShellUnsentDescription' : 'uiAppDraftRefusedHint',
                ),
              ),
              ...refused.map(card),
              if (!viewer &&
                  refused.where((info) => !info.needsChoice).length > 1)
                ApButton.outline(
                  label: trKey('uiShellUnsentRetryAll'),
                  icon: ApIcons.refreshCw,
                  onPressed: busy
                      ? null
                      : () => _send([
                          for (final info in refused)
                            if (!info.needsChoice) info.draft,
                        ]),
                ),
            ],
            if (waiting.isNotEmpty) ...[
              DraftSection(
                title: trKey('uiAppTxDraftNotPosted', {
                  'count': waiting.length,
                }),
                hint: trKey(
                  viewer
                      ? 'uiShellUnsentDescription'
                      : 'uiAppTxDraftNotPostedHint',
                ),
              ),
              ApCard.rows(
                rows: [
                  for (final info in waiting)
                    DraftRow(
                      info: info,
                      sending: _sending == info.draft.clientRef,
                      onTap: busy ? null : () => _open(info, !viewer),
                    ),
                ],
              ),
            ],
            if (posted.isNotEmpty) ...[
              DraftSection(
                title: trKey('uiAppTxDraftPosted', {'count': posted.length}),
                hint: trKey('uiAppTxDraftPostedHint'),
              ),
              ...posted.map(card),
            ],
            for (final group in others)
              OtherLedgerDrafts(
                key: ValueKey(group.ledgerId),
                group: group,
                refs: _otherRefs[group.ledgerId] ?? TxRefs.empty,
                busy: busy,
                onSwitch: () => _switchTo(group),
                onMoveAll: () => _moveAll(group),
                onDeleteAll: () => _deleteAll(group),
                onOpen: (info) => _openOther(group, info),
              ),
          ],
        );
      },
    );
  }
}
