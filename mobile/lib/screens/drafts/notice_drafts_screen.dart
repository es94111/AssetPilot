import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../platform/notification_capture.dart';
import '../../ui/ui.dart';
import '../ledger_screen.dart';
import '../transaction_form_screen.dart';
import '../transactions/tx_filter.dart';
import '../transactions/tx_source.dart';

/// 從手機通知來的草稿。一筆只要決定一件事：看過再入帳，或是捨棄。
class NotificationDraftsScreen extends StatefulWidget {
  final VoidCallback? onLedgerChanged;
  final VoidCallback onPosted;

  const NotificationDraftsScreen({
    super.key,
    this.onLedgerChanged,
    required this.onPosted,
  });

  @override
  State<NotificationDraftsScreen> createState() =>
      _NotificationDraftsScreenState();
}

class _NotificationDraftsScreenState extends State<NotificationDraftsScreen> {
  @override
  void initState() {
    super.initState();
    NotificationCapturePlatform.retry();
  }

  Future<void> _openLedgerPicker() async {
    await Navigator.of(context).push(
      ApPageRoute(
        builder: (_) => LedgerScreen(onLedgerChanged: widget.onLedgerChanged),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _review(NotificationDraft draft) async {
    final saved = await Navigator.of(context, rootNavigator: true).push<bool>(
      ApPageRoute(
        fullscreenDialog: true,
        builder: (_) => TransactionFormScreen(notificationDraft: draft),
      ),
    );
    if (mounted && saved == true) widget.onPosted();
  }

  Future<void> _discard(_Notice notice) async {
    final discard = await apConfirm(
      context,
      title: trKey('notificationCaptureDiscard'),
      message: '${notice.spoken}\n${trKey('notificationCaptureDiscardHint')}',
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!discard || !mounted) return;
    try {
      await NotificationCapturePlatform.discard(notice.draft);
    } catch (_) {
      if (mounted) {
        apToast(
          context,
          trKey('notificationCaptureStorageError'),
          kind: ApToastKind.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('notificationCaptureDrafts'),
    actions: const [ApHideAmountsButton()],
    body: ValueListenableBuilder(
      valueListenable: NotificationCapturePlatform.snapshot,
      builder: (context, snapshot, _) {
        final personal =
            snapshot.ownerId != null &&
            ApiClient.instance.isPersonalLedgerFor(snapshot.ownerId!);
        return ApRefresh(
          onRefresh: NotificationCapturePlatform.retry,
          child: LayoutBuilder(
            builder: (context, box) {
              final side = ((box.maxWidth - ApLayout.form) / 2).clamp(
                0.0,
                double.infinity,
              );
              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (snapshot.drafts.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: ApEmptyState(
                        title: trKey('uiAppNoticeEmptyTitle'),
                        message: trKey('notificationCaptureEmptyDrafts'),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        side + 16,
                        4,
                        side + 16,
                        ApScaffold.bottomPadding(context),
                      ),
                      sliver: SliverList.list(
                        children: [
                          if (!personal)
                            _PersonalOnly(onPick: _openLedgerPicker)
                          else
                            Text(
                              trKey('uiAppNoticeIntro'),
                              style: ApType.body.copyWith(
                                color: context.ap.text2,
                              ),
                            ),
                          const SizedBox(height: 12),
                          for (final notice in _sorted(snapshot.drafts))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _NoticeCard(
                                notice: notice,
                                onReview:
                                    personal && !notice.draft.pendingRecognition
                                    ? () => _review(notice.draft)
                                    : null,
                                onDiscard: () => _discard(notice),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    ),
  );

  /// 現在就能決定的排前面，還在等辨識的排後面。
  static List<_Notice> _sorted(List<NotificationDraft> drafts) => [
    for (final waiting in [false, true])
      for (final draft in drafts)
        if (draft.pendingRecognition == waiting) _Notice(draft),
  ];
}

/// 把一則通知寫成一筆帳的樣子。使用者改過的內容優先。
class _Notice {
  _Notice(this.draft);

  final NotificationDraft draft;

  String? _read(String key, String? own) {
    final edited = draft.edits?[key];
    return edited is String ? edited : own;
  }

  String get title {
    final name = _read('note', draft.merchant)?.trim() ?? '';
    return name.isEmpty ? draft.sourceName : name;
  }

  num? get amount => num.tryParse(_read('amount', draft.amount) ?? '');

  String get currency => _read('currency', draft.currency) ?? '';

  String get _time {
    final time = draft.occurredAt ?? draft.receivedAt;
    return time == null ? '' : txTimeLabel(time.toLocal(), txToday());
  }

  String get subtitle => [
    if (title != draft.sourceName) draft.sourceName,
    _time,
    trKey(switch (draft.status) {
      'ready' => 'notificationCaptureDraftReady',
      'queued' => 'notificationCaptureQueued',
      _ => 'notificationCaptureReview',
    }),
  ].where((text) => text.isNotEmpty).join(' · ');

  /// 刪除前說清楚是哪一筆。
  String get spoken => [
    title,
    if (amount case final value?)
      amountsHidden.value
          ? hiddenAmount
          : formatMoney(value, currency: currency, symbol: true),
    _time,
  ].where((text) => text.isNotEmpty).join(' · ');
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.notice,
    required this.onReview,
    required this.onDiscard,
  });

  final _Notice notice;

  /// 還在等辨識，或不在個人帳本時是 null。
  final VoidCallback? onReview;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final draft = notice.draft;
    Widget line(String text, Color color) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Text(text, style: ApType.body.copyWith(color: color)),
    );
    return ApCard(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApRow(
            leading: const ApIconBadge(icon: ApIcons.receiptText),
            title: notice.title,
            subtitle: notice.subtitle,
            amount: switch (notice.amount) {
              final num amount => ApMoney.flow(
                amount,
                ApFlow.expense,
                currency: notice.currency,
              ),
              null => null,
            },
          ),
          if (draft.possibleDuplicate)
            line(trKey('notificationCaptureCompare'), p.warn),
          if (draft.pendingRecognition)
            line(trKey('uiAppNoticeQueuedHint'), p.text2),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // 捨棄和入帳分在兩邊，才不會按錯。
                ApIconButton(
                  icon: ApIcons.trash2,
                  label: trKey('notificationCaptureDiscard'),
                  color: p.danger,
                  onPressed: onDiscard,
                ),
                if (onReview != null)
                  Flexible(
                    child: ApButton.outline(
                      label: trKey(
                        draft.status == 'ready'
                            ? 'uiAppNoticeOpen'
                            : 'uiAppNoticeFill',
                      ),
                      onPressed: onReview,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 通知草稿只能記到個人帳本。
class _PersonalOnly extends StatelessWidget {
  const _PersonalOnly({required this.onPick});

  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) => ApCard.rows(
    rows: [
      ApRow(
        leading: ApIconBadge(
          icon: ApIcons.notebookText,
          color: context.ap.warn,
        ),
        title: trKey('notificationCapturePersonalLedger'),
        subtitle: trKey('notificationCapturePickLedger'),
        chevron: true,
        onTap: onPick,
      ),
    ],
  );
}
