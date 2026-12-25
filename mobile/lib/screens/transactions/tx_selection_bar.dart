import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/shell.dart';
import '../../ui/ui.dart';
import 'tx_refs.dart';

/// 多選時取代頁面標題：選了幾筆、合計多少。
class TxSelectionTitle extends StatelessWidget {
  const TxSelectionTitle({
    super.key,
    required this.items,
    this.oneAccount = false,
  });

  final List<Txn> items;

  /// 只看一個帳戶時，轉帳是那個帳戶的進出，算進合計。
  final bool oneAccount;

  @override
  Widget build(BuildContext context) {
    // 沒有篩帳戶時，轉帳只是換口袋，不算進合計。
    final counted = items.where((tx) => oneAccount || !tx.isTransfer);
    final total = counted.fold<num>(
      0,
      (sum, tx) => sum + txSigned(tx, tx.amount),
    );
    const title = ApType.title;
    return ConstrainedBox(
      // 和原本的標題一樣高，進多選時清單才不會上下跳。
      constraints: BoxConstraints(
        minHeight: MediaQuery.textScalerOf(context)
            .scale(title.fontSize! * title.height!),
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: MediaQuery.withClampedTextScaling(
          // 和導覽列一樣只放大一點，長的金額才放得下。
          maxScaleFactor: 1.3,
          child: Semantics(
            liveRegion: true,
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  trKey('uiAppTxSelected', {'count': items.length}),
                  style: ApType.section,
                ),
                if (counted.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Text(
                        trKey('uiAppTxTotal'),
                        style: ApType.body.copyWith(color: context.ap.text2),
                      ),
                      ApMoney(
                        total,
                        sign: ApSign.always,
                        style: ApType.amountRow,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 多選時底部的四個動作。
class TxSelectionBar extends StatelessWidget {
  const TxSelectionBar({
    super.key,
    required this.busy,
    required this.onCategory,
    required this.onDate,
    required this.onTags,
    required this.onDelete,
  });

  final bool busy;
  final VoidCallback onCategory;
  final VoidCallback onDate;
  final VoidCallback onTags;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Row(
            children: [
              for (final (icon, label, action, danger) in [
                (
                  ApIcons.shapes,
                  trKey('uiAppTxChangeCategory'),
                  onCategory,
                  false,
                ),
                (
                  ApIcons.calendarDays,
                  trKey('uiAppTxChangeDate'),
                  onDate,
                  false,
                ),
                (ApIcons.tag, trKey('uiAppTxTags'), onTags, false),
                (ApIcons.trash2, trKey('commonDelete'), onDelete, true),
              ])
                Expanded(
                  child: _Action(
                    icon: icon,
                    label: label,
                    color: danger ? p.danger : p.text,
                    onTap: busy ? null : action,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = onTap == null ? context.ap.text3 : color;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(ApCorner.control),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: ink),
                const SizedBox(height: 2),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: ApType.sub.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 有底部導覽時，用 [bar] 蓋住導覽，兩排按鈕才不會疊在一起。[bar] 是 null 就不蓋。
///
/// 高度剛好是頁面下緣到螢幕底部，所以換成多選時清單不會移動。
class TxNavCover extends StatefulWidget {
  const TxNavCover({super.key, required this.bar, required this.child});

  final Widget? bar;
  final Widget child;

  /// 這一頁下面有沒有手機的底部導覽。
  static bool applies(BuildContext context) =>
      context.findAncestorWidgetOfExactType<ApShell>() != null &&
      ApShell.isCompact(context);

  @override
  State<TxNavCover> createState() => _TxNavCoverState();
}

class _TxNavCoverState extends State<TxNavCover> {
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) {
    // 切到別的分頁時不能還蓋在上面。
    final bar = Visibility.of(context) ? widget.bar : null;
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (context, info) {
        if (bar == null) return const SizedBox.shrink();
        final p = context.ap;
        final bottom = MatrixUtils.transformPoint(
          info.childPaintTransform,
          Offset(0, info.childSize.height),
        ).dy;
        final safe = MediaQueryData.fromView(View.of(context)).padding.bottom;
        return Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Material(
            color: p.surface,
            shape: Border(top: BorderSide(color: p.line)),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: info.overlaySize.height - bottom,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(8, 0, 8, safe),
                child: bar,
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
