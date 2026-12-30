import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'tx_refs.dart';

/// 交易清單的一列。多選時左邊換成勾選圓。
class TxRow extends StatelessWidget {
  const TxRow({
    super.key,
    required this.tx,
    required this.refs,
    required this.onTap,
    this.onLongPress,
    this.selecting = false,
    this.selected = false,
    this.current = false,
    this.signed = false,
    this.glow,
    this.date,
  });

  final Txn tx;
  final TxRefs refs;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selecting;
  final bool selected;

  /// 平板右邊正在看的那一筆。
  final bool current;

  /// 只看一個帳戶，轉帳也寫出正負號。
  final bool signed;

  /// 剛記好、剛改好的，底色亮一下。只給眼睛看，不朗讀成選取中。
  final Animation<double>? glow;

  /// 清單沒有依日期分組時，寫在次行最前面。
  final String? date;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    // 字級很大時金額自己一行，補充放在它左邊，一個畫面才看得到比較多列。
    final large = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final note = _note();
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selecting ? selected : current,
        child: _Ground(
          color: (selecting ? selected : current) ? p.accentSoft : p.surface,
          glow: glow,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            // 名稱最多兩行，完整的名稱在明細裡。
            child: DefaultTextStyle.merge(
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              child: ApRow(
                leading: selecting ? _Check(selected) : TxBadge(tx, refs),
                title: refs.title(tx),
                tags: [
                  if (tx.tags.isNotEmpty) TxTagLabel(tx.tags.first.name),
                  if (tx.tags.length > 1) TxTagLabel('+${tx.tags.length - 1}'),
                ],
                subtitle: [
                  ?date,
                  refs.subtitle(tx),
                ].where((part) => part.isNotEmpty).join(' · '),
                amount: large && note != null
                    ? Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          DefaultTextStyle.merge(
                            style: ApType.sub.copyWith(color: p.text3),
                            child: IconTheme.merge(
                              data: IconThemeData(size: 20, color: p.text3),
                              child: note,
                            ),
                          ),
                          TxAmount(tx, signed: signed),
                        ],
                      )
                    : TxAmount(tx, signed: signed),
                note: large ? null : note,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget? _note() {
    final share = tx.reportCategoryAmount;
    final icons = [
      if (tx.linkedInvoice != null)
        Icon(
          ApIcons.receiptText,
          semanticLabel: trKey('featuresInvoicesTitle'),
        ),
      if (tx.attachmentCount > 0)
        Icon(
          ApIcons.image,
          semanticLabel: trKey('featuresTransactionsPhotoCount', {
            'count': tx.attachmentCount,
          }),
        ),
      if (tx.aiCreated || tx.noteAiModified)
        Icon(
          ApIcons.sparkles,
          semanticLabel: trKey(
            tx.aiCreated
                ? 'featuresTransactionsAiCreated'
                : 'featuresTransactionsNoteAiModified',
          ),
        ),
      if (tx.excludeFromStats && !tx.isTransfer)
        Text(trKey('uiAppTxExcludedShort')),
    ];
    final lines = [
      if (txIsForeign(tx)) TxAbout(tx.amount),
      if (share != null && share != tx.amount)
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [Text(trKey('uiAppTxCategoryShare')), ApMoney(share)],
        ),
      if (icons.isNotEmpty)
        Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: icons),
    ];
    return switch (lines) {
      [] => null,
      [final only] => only,
      _ => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: lines,
      ),
    };
  }
}

/// 一列的底色。沒有要亮的也走同一個結構，亮完時正在按的才不會中斷。
class _Ground extends StatelessWidget {
  const _Ground({required this.color, required this.glow, required this.child});

  final Color color;
  final Animation<double>? glow;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glow = this.glow ?? kAlwaysCompleteAnimation;
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: glow,
      builder: (context, child) => Material(
        color: Color.lerp(
          color,
          context.ap.fresh,
          apGlow(glow.value, still: still),
        ),
        child: child,
      ),
      child: child,
    );
  }
}

/// 店名旁邊的標籤，太長時縮短，完整的在明細裡。
class TxTagLabel extends StatelessWidget {
  const TxTagLabel(this.name, {super.key});

  final String name;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 140),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: context.ap.surface2,
      borderRadius: BorderRadius.circular(ApCorner.tag),
    ),
    child: Text(
      name,
      maxLines: 1,
      style: ApType.tiny.copyWith(color: context.ap.text2),
    ),
  );
}

class _Check extends StatelessWidget {
  const _Check(this.on);

  final bool on;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return SizedBox.square(
      dimension: 40,
      child: Center(
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? p.accent : null,
            border: on ? null : Border.all(color: p.lineStrong, width: 1.5),
          ),
          child: on ? Icon(ApIcons.check, size: 16, color: p.onAccent) : null,
        ),
      ),
    );
  }
}
