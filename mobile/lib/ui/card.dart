import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../l10n.dart';
import 'icons.dart';
import 'money.dart';
import 'palette.dart';

/// 白色卡片。淺色用陰影，深色用細邊線。卡片裡不要再放卡片。
///
/// 放清單時用 [ApCard.rows]，會自動在列和列之間畫內縮的細線。
class ApCard extends StatelessWidget {
  const ApCard({
    super.key,
    required Widget this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  }) : header = null,
       rows = null,
       dividerInset = 0;

  /// 一張卡放多列 [ApRow]。[dividerInset] 是細線左邊的起點，
  /// 有圖示的列用預設值，沒有圖示的列給 16。
  const ApCard.rows({
    super.key,
    this.header,
    required List<Widget> this.rows,
    this.dividerInset = 68,
  }) : child = null,
       padding = EdgeInsets.zero,
       onTap = null;

  final Widget? child;
  final Widget? header;
  final List<Widget>? rows;
  final double dividerInset;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final dark = Theme.of(context).brightness == Brightness.dark;
    const radius = BorderRadius.all(Radius.circular(ApCorner.card));
    final rows = this.rows;
    final content = Padding(
      padding: padding,
      child: rows == null
          ? child
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?header,
                for (final (index, row) in rows.indexed) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      color: p.line,
                      indent: dividerInset,
                      endIndent: 16,
                    ),
                  row,
                ],
              ],
            ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: dark ? null : ApShadow.card,
      ),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: dark ? BorderSide(color: p.line) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? content : InkWell(onTap: onTap, child: content),
      ),
    );
  }
}

/// 卡片標題，右邊最多一個「目的頁 ›」連結。
class ApCardHeader extends StatelessWidget {
  const ApCardHeader({
    super.key,
    required this.title,
    this.link,
    this.onLink,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 4, 0),
  });

  final String title;

  /// 連結的文字，例如「全部」。要一起給 [onLink]。
  final String? link;
  final VoidCallback? onLink;

  /// 不是連結時，右邊的一小段文字或金額。
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: ApLayout.touch),
      child: Row(
        children: [
          Expanded(
            // 字放很大時，右邊的文字換到下一行，不擠標題。
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Semantics(
                  header: true,
                  child: Text(title, style: ApType.section),
                ),
                ?trailing,
              ],
            ),
          ),
          if (trailing != null) const SizedBox(width: 12),
          if (link != null)
            ApLink(
              label: link!,
              onTap: onLink,
              // 只聽到「全部」不知道是什麼的全部。
              semanticsLabel: '$title，$link',
            ),
        ],
      ),
    ),
  );
}

/// 「目的頁 ›」連結。
class ApLink extends StatelessWidget {
  const ApLink({
    super.key,
    required this.label,
    required this.onTap,
    this.semanticsLabel,
  });

  final String label;
  final VoidCallback? onTap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final color = context.ap.accentText;
    return Semantics(
      button: true,
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(ApCorner.control),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: ApLayout.touch,
              minWidth: ApLayout.touch,
            ),
            padding: const EdgeInsets.only(left: 12, right: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: ApType.body.copyWith(
                    fontSize: 14,
                    height: 20 / 14,
                    fontWeight: FontWeight.w500,
                    color: color,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(ApIcons.chevronRight, size: 18, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 清單的一列：圖示、主行、次行、右側金額與補充。整列可以按。
///
/// 金額放 [amount]（`ApMoney`），下面的小字放 [note]。字級放大時金額會移到
/// 下一行，不會和主行擠在一起。
class ApRow extends StatelessWidget {
  const ApRow({
    super.key,
    this.leading,
    required this.title,
    this.titleNote,
    this.tags = const [],
    this.subtitle,
    this.amount,
    this.note,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.chevron = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  /// 通常是 `ApCategoryBadge`。
  final Widget? leading;
  final String title;

  /// 標題後面的小字，例如股票代號。
  final String? titleNote;

  /// 主行後面的小標，例如交易的標籤。放不下時換到下一行。
  final List<Widget> tags;
  final String? subtitle;
  final Widget? amount;

  /// 金額下面的補充，例如「今天」、`ApChange` 或小圖示。
  final Widget? note;

  /// 不是金額的東西，例如開關。
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 右邊加 ›，用在設定這類會打開下一頁的列。
  final bool chevron;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final line = titleNote == null
        ? Text(title, style: ApType.row)
        : Text.rich(
            TextSpan(
              text: title,
              children: [
                TextSpan(
                  text: '\u2002$titleNote',
                  style: ApType.sub.copyWith(color: p.text2),
                ),
              ],
            ),
            style: ApType.row,
          );
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tags.isEmpty)
          line
        else
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [line, ...tags],
          ),
        if (subtitle != null)
          Text(subtitle!, style: ApType.sub.copyWith(color: p.text3)),
      ],
    );
    final hasAmount = amount != null || note != null;
    final money = DefaultTextStyle.merge(
      textAlign: TextAlign.end,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (amount != null)
            DefaultTextStyle.merge(style: ApType.amountRow, child: amount!),
          if (note != null)
            DefaultTextStyle.merge(
              style: ApType.sub.copyWith(color: p.text3),
              child: IconTheme.merge(
                data: IconThemeData(size: 16, color: p.text3),
                child: note!,
              ),
            ),
        ],
      ),
    );
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: ApLayout.rowPhone),
      child: Padding(
        padding: padding.add(const EdgeInsets.symmetric(vertical: 10)),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: stacked && hasAmount
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [text, const SizedBox(height: 4), money],
                    )
                  : text,
            ),
            if (hasAmount && !stacked) ...[const SizedBox(width: 12), money],
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
            if (chevron) ...[
              const SizedBox(width: 4),
              Icon(ApIcons.chevronRight, size: 18, color: p.text3),
            ],
          ],
        ),
      ),
    );
    if (onTap == null && onLongPress == null) {
      return trailing == null ? MergeSemantics(child: row) : row;
    }
    return MergeSemantics(
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          button: true,
          child: InkWell(onTap: onTap, onLongPress: onLongPress, child: row),
        ),
      ),
    );
  }
}

/// 日期標題：`12/24 週四　今天`，右邊是當日支出。
class ApDateHeader extends StatelessWidget {
  const ApDateHeader({
    super.key,
    required this.date,
    required this.today,
    this.expense,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 6),
  });

  final DateTime date;

  /// 帳本時區的今天，用來寫「今天、昨天」。
  final DateTime today;

  /// 當日支出，給正數。沒有支出就不要給。
  final num? expense;
  final EdgeInsets padding;

  static String text(DateTime date, DateTime today) {
    final days = trKey('uiAppWeekdays').split(',');
    final name = switch (DateUtils.dateOnly(today)
        .difference(DateUtils.dateOnly(date))
        .inHours) {
      // 用小時四捨五入，避開日光節約時間那天只有 23 小時。
      >= -1 && <= 1 => '\u3000${trKey('featuresCalendarToday')}',
      >= 23 && <= 25 => '\u3000${trKey('uiAppYesterday')}',
      _ => '',
    };
    final year = date.year == today.year ? '' : '${date.year}/';
    return '$year${date.month}/${date.day} ${days[date.weekday - 1]}$name';
  }

  @override
  Widget build(BuildContext context) {
    final style = ApType.body.copyWith(
      fontSize: 14,
      height: 20 / 14,
      color: context.ap.text2,
    );
    return Semantics(
      header: true,
      container: true,
      child: Padding(
        padding: padding,
        // 撐滿整列，黏在頂端時日期與金額才會各靠一邊。
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(
                text(date, today),
                style: style.copyWith(fontWeight: FontWeight.w600),
              ),
              if (expense != null)
                ApMoney.flow(
                  expense!,
                  ApFlow.expense,
                  style: style.copyWith(fontWeight: FontWeight.w500),
                  color: context.ap.text2,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 一天的交易：日期標題捲動時黏在頂端，被下一天推走。放進 `CustomScrollView`。
class ApDaySliver extends StatelessWidget {
  const ApDaySliver({
    super.key,
    required this.date,
    required this.today,
    this.expense,
    this.headerLines = 1,
    required this.rows,
  });

  final DateTime date;
  final DateTime today;
  final num? expense;

  /// 標題要留幾行高。字級很大、金額又很長時給 2，金額會換到下一行。
  final int headerLines;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      SliverPersistentHeader(
        pinned: true,
        delegate: _DayHeader(
          // 固定高度是 Flutter 的要求，跟著系統字級算。
          height: MediaQuery.textScalerOf(context).scale(20) * headerLines + 16,
          background: context.ap.bg,
          child: ApDateHeader(date: date, today: today, expense: expense),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        sliver: SliverToBoxAdapter(child: ApCard.rows(rows: rows)),
      ),
    ],
  );
}

class _DayHeader extends SliverPersistentHeaderDelegate {
  const _DayHeader({
    required this.height,
    required this.background,
    required this.child,
  });

  final double height;
  final Color background;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      ColoredBox(
        // 還沒黏住時保持透明，才不會蓋掉頁面頂端的淡色。
        color: shrinkOffset > 0 ? background : Colors.transparent,
        child: Align(alignment: Alignment.bottomCenter, child: child),
      );

  @override
  bool shouldRebuild(_DayHeader old) =>
      old.height != height ||
      old.background != background ||
      old.child != child;
}

/// 卡片的內容，右上角可以有一顆按鈕，例如 ✕ 或「收起來」。
///
/// 按鈕比內容靠近邊 12 點，看起來才和卡片的邊對齊。用留白排出來，不用位移：位移出去的
/// 部分按不到。放在沒有留白的卡片裡，留白寫在 [padding]。
class ApCardBody extends StatelessWidget {
  const ApCardBody({
    super.key,
    required this.padding,
    required this.head,
    this.corner,
    this.children = const [],
  });

  final EdgeInsets padding;

  /// 按鈕左邊的內容，通常是標題和說明。
  final Widget head;
  final Widget? corner;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final out = corner == null ? 0.0 : 12.0;
    return Padding(
      padding: padding.copyWith(
        top: padding.top - out,
        right: padding.right - out,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(top: out),
                  child: head,
                ),
              ),
              ?corner,
            ],
          ),
          for (final child in children)
            Padding(
              padding: EdgeInsets.only(right: out),
              child: child,
            ),
        ],
      ),
    );
  }
}
