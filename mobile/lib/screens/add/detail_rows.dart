import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import 'add_form.dart';

/// 日期寫成今天、昨天、12/20；不是今年時加上年份。
String addDateText(DateTime date) {
  final today = LedgerClock.today();
  if (date == today) return trKey('featuresCalendarToday');
  if (date == DateTime(today.year, today.month, today.day - 1)) {
    return trKey('uiAppYesterday');
  }
  final day = '${date.month}/${date.day}';
  return date.year == today.year ? day : '${date.year}/$day';
}

/// 帳戶、日期、店名備註三個小標籤。
class DetailRow extends StatelessWidget {
  const DetailRow({
    super.key,
    required this.form,
    required this.onAccount,
    required this.onDate,
    required this.onNote,
  });

  final AddForm form;
  final VoidCallback onAccount;
  final VoidCallback onDate;
  final VoidCallback onNote;

  @override
  Widget build(BuildContext context) {
    final account = form.account;
    final accountWrong = form.problem == AddProblem.account;
    final dateWrong = form.problem == AddProblem.date;
    final note = form.note.trim();
    final accountChip = Flash(
      times: form.accountSwitches,
      builder: (on) => _LabelledChip(
        chipKey: const ValueKey('add-account'),
        label: trKey('featuresCommonAccount'),
        text: account?.name ?? trKey('uiAddPickAccount'),
        icon: accountWrong ? ApIcons.circleAlert : ApIcons.wallet,
        highlighted: on || accountWrong,
        dropdown: true,
        onTap: onAccount,
      ),
    );
    final dateChip = _LabelledChip(
      chipKey: const ValueKey('add-date'),
      label: trKey('dashboardTableDate'),
      text: form.dateMissing ? trKey('uiAddPickDate') : addDateText(form.date),
      icon: dateWrong ? ApIcons.circleAlert : null,
      highlighted: dateWrong,
      dropdown: true,
      onTap: onDate,
    );
    final noteChip = _LabelledChip(
      chipKey: const ValueKey('add-note'),
      label: trKey('featuresCommonNote'),
      // 小手機放不下完整的提示時用短的，三個標籤才能排在同一行。
      text: note.isNotEmpty
          ? note
          : MediaQuery.sizeOf(context).width < 380
          ? trKey('featuresCommonNote')
          : trKey('uiAddNote'),
      icon: note.isEmpty ? ApIcons.plus : ApIcons.pencil,
      onTap: onNote,
    );
    // 字放大或帳戶名稱很長時換行，不擠成一團。
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: MediaQuery.sizeOf(context).width < 380 ? 6 : 8,
        children: [if (!form.isTransfer) accountChip, dateChip, noteChip],
      ),
    );
  }
}

class _LabelledChip extends StatelessWidget {
  const _LabelledChip({
    required this.chipKey,
    required this.label,
    required this.text,
    required this.onTap,
    this.icon,
    this.dropdown = false,
    this.highlighted = false,
  });

  final Key chipKey;

  /// 朗讀時先說是什麼欄位，例如「帳戶，行動支付」。
  final String label;
  final String text;
  final IconData? icon;
  final bool dropdown;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      label: label,
      child: ApChip(
        key: chipKey,
        label: text.length > 24 ? '${text.substring(0, 24)}…' : text,
        icon: icon,
        dropdown: dropdown,
        selected: highlighted,
        onTap: onTap,
      ),
    ),
  );
}

/// 帳戶或幣別自己換了時，標籤亮一下。
class Flash extends StatefulWidget {
  const Flash({super.key, required this.times, required this.builder});

  final int times;
  final Widget Function(bool on) builder;

  @override
  State<Flash> createState() => _FlashState();
}

class _FlashState extends State<Flash> {
  Timer? _timer;
  bool _on = false;

  @override
  void didUpdateWidget(Flash old) {
    super.didUpdateWidget(old);
    if (widget.times == old.times) return;
    _timer?.cancel();
    _on = true;
    _timer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _on = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Semantics(liveRegion: _on, child: widget.builder(_on));
}

/// 標籤、照片、掃收據、更多。填過的變成看得到的小標籤，排在最前面。
class ExtrasRow extends StatelessWidget {
  const ExtrasRow({
    super.key,
    required this.form,
    required this.photoCount,
    required this.scanning,
    required this.onTags,
    required this.onPhotos,
    required this.onScan,
    required this.onMore,
  });

  final AddForm form;
  final int photoCount;
  final bool scanning;
  final VoidCallback onTags;
  final VoidCallback onPhotos;
  final VoidCallback onScan;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    if (form.isTransfer) {
      // 轉帳沒有這些欄位。切過來以前填過的，要說清楚不會存。
      if (photoCount == 0 && form.tagIds.isEmpty) return const SizedBox();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Text(
          trKey('uiAddTransferNoExtras'),
          style: ApType.sub.copyWith(color: p.text2),
        ),
      );
    }
    final chips = [
      for (final id in form.tagIds)
        ApChip(
          key: ValueKey('add-tag-$id'),
          label: _tagName(id),
          icon: ApIcons.tag,
          selected: true,
          onTap: onTags,
          onRemove: () => form.removeTag(id),
        ),
      if (photoCount > 0)
        ApChip(
          key: const ValueKey('add-photos'),
          label: trKey('uiAddPhotoCount', {'count': photoCount}),
          icon: ApIcons.image,
          selected: true,
          onTap: onPhotos,
        ),
      if (form.excludeFromStats)
        ApChip(
          key: const ValueKey('add-excluded'),
          label: trKey('featuresCommonExcludeFromStats'),
          selected: true,
          onTap: onMore,
          onRemove: () => form.setExcluded(false),
        ),
    ];
    Widget action(String name, IconData icon, String label, VoidCallback tap) =>
        TextButton(
          key: ValueKey('add-$name'),
          onPressed: tap,
          style: TextButton.styleFrom(
            foregroundColor: p.text2,
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 6),
              Text(
                label,
                style: ApType.body.copyWith(fontWeight: FontWeight.w500),
              ),
            ],
          ),
        );
    final actions = [
      if (form.tagIds.isEmpty)
        action('tags', ApIcons.tag, trKey('uiAddTags'), onTags),
      if (photoCount == 0)
        action('photo', ApIcons.camera, trKey('uiAddPhotos'), onPhotos),
      action(
        'scan',
        ApIcons.scanLine,
        trKey(scanning ? 'featuresTransactionsScanningReceipt' : 'uiAddScan'),
        onScan,
      ),
      action('more', ApIcons.ellipsis, trKey('uiAddMore'), onMore),
    ];
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth - 24),
          child: Row(
            mainAxisAlignment: chips.isEmpty
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              for (final chip in chips)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: chip,
                ),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }

  String _tagName(String id) =>
      [
        ...form.tags,
        ...?form.existing?.tags,
      ].where((tag) => tag.id == id).firstOrNull?.name ??
      trKey('uiAddTags');
}
