import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../offline/draft_groups.dart';
import '../../offline/offline_draft_core.dart';
import '../../offline/offline_draft_service.dart';
import '../../platform/notification_capture.dart';
import '../../ui/ui.dart';
import '../drafts/other_ledgers.dart' show draftPlaces;
import '../notification_capture_screens.dart';
import '../offline_drafts_screen.dart';

/// 等著處理的草稿有幾筆。
class TxDraftCount {
  const TxDraftCount({
    this.unposted = 0,
    this.photosOnly = 0,
    this.notices = 0,
    this.places = '',
  });

  /// 還沒入帳的離線草稿。
  final int unposted;

  /// 交易已經在帳上，只差照片沒傳。
  final int photosOnly;

  /// 從手機通知來的草稿。
  final int notices;

  /// 有其他帳本的草稿時，寫出哪一本幾筆；都在目前這本時是空字串。
  final String places;

  int get offline => unposted + photosOnly;
  int get total => unposted + photosOnly + notices;
}

/// 監看草稿數量，包含其他帳本的離線草稿。
class TxDraftWatcher extends StatefulWidget {
  const TxDraftWatcher({super.key, required this.builder});

  final Widget Function(BuildContext context, TxDraftCount count) builder;

  @override
  State<TxDraftWatcher> createState() => _TxDraftWatcherState();
}

class _TxDraftWatcherState extends State<TxDraftWatcher> {
  late final _sources = Listenable.merge([
    OfflineDraftService.instance.changes,
    NotificationCapturePlatform.snapshot,
    NotificationCapturePlatform.supported,
  ]);
  TxDraftCount _count = const TxDraftCount();

  @override
  void initState() {
    super.initState();
    _sources.addListener(_read);
    _read();
  }

  @override
  void dispose() {
    _sources.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    final service = OfflineDraftService.instance;
    var groups = const <DraftGroup>[];
    if (service.pendingCount.value > 0) {
      try {
        groups = await service.groups();
      } catch (_) {
        // 讀不到手機裡的草稿時不擋住這一頁，草稿頁會說明。
      }
    }
    if (!mounted) return;
    final waiting = [
      for (final group in groups) ...group.drafts.where(isOutstanding),
    ];
    final posted = waiting
        .where((draft) => draft.postedTransactionId != null)
        .length;
    setState(
      () => _count = TxDraftCount(
        unposted: waiting.length - posted,
        photosOnly: posted,
        notices: NotificationCapturePlatform.supported.value
            ? NotificationCapturePlatform.snapshot.value.drafts.length
            : 0,
        places: groups.skip(1).any((group) => group.outstanding > 0)
            ? draftPlaces(groups)
            : '',
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _count);
}

/// 清單最上面的提醒。沒有草稿時不佔位置。
class TxDraftNotice extends StatelessWidget {
  const TxDraftNotice({
    super.key,
    required this.onTap,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 8),
  });

  final VoidCallback onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => TxDraftWatcher(
    builder: (context, count) {
      if (count.total == 0) return const SizedBox.shrink();
      final waiting = count.unposted + count.notices;
      final photos = count.photosOnly;
      return Padding(
        padding: padding,
        child: ApCard.rows(
          rows: [
            ApRow(
              leading: ApIconBadge(
                icon: ApIcons.inbox,
                color: waiting > 0 ? context.ap.warn : null,
              ),
              title: waiting > 0
                  ? trKey('uiAppTxDraftWaiting', {'count': waiting})
                  : trKey('uiAppTxDraftPhotos', {'count': photos}),
              subtitle: count.places.isNotEmpty
                  ? count.places
                  : waiting > 0
                  ? photos > 0
                        ? trKey('uiAppTxDraftAlsoPhotos', {'count': photos})
                        : trKey('uiAppTxDraftWaitingHint')
                  : trKey('uiAppTxDraftPhotosHint'),
              chevron: true,
              onTap: onTap,
            ),
          ],
        ),
      );
    },
  );
}

/// 打開草稿。手機能讀通知時先問要看哪一種；沒有打開就回傳 false。
Future<bool> txOpenDrafts(
  BuildContext context, {
  required VoidCallback? onLedgerChanged,
  required VoidCallback onPosted,
}) async {
  var source = 'offline';
  if (NotificationCapturePlatform.supported.value) {
    final picked = await apPickOption<String>(
      context,
      title: trKey('uiAppTxDrafts'),
      options: [
        ApOption(
          'offline',
          trKey('offlineDraftsTitle'),
          detail: trKey('uiAppTxDraftOfflineHint'),
          leading: const ApIconBadge(icon: ApIcons.cloudOff, small: true),
        ),
        ApOption(
          'notification',
          trKey('notificationCaptureDrafts'),
          detail: trKey('uiAppTxDraftNoticeHint'),
          leading: const ApIconBadge(icon: ApIcons.inbox, small: true),
        ),
      ],
    );
    if (picked == null) return false;
    source = picked.value;
  }
  if (!context.mounted) return false;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => source == 'offline'
          ? const OfflineDraftsScreen()
          : NotificationDraftsScreen(
              onLedgerChanged: onLedgerChanged,
              onPosted: onPosted,
            ),
    ),
  );
  return true;
}
