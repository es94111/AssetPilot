import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'board_rows.dart';

/// 一欄多寬、字多大。
class BoardSizes {
  const BoardSizes(this.name, this.cells, this.style);

  final double name;

  /// 十二個月、合計、比例。
  final List<double> cells;
  final TextStyle style;

  double get total => name + cells.fold<double>(0, (sum, width) => sum + width);

  /// 到第 [month] 個月為止，右邊在哪裡。
  double endOf(int month) =>
      name + cells.take(month + 1).fold<double>(0, (sum, width) => sum + width);
}

double boardPad(BoardSizes sizes, int index) => index == 13 ? 14 : 8;

/// 最近一個月的底色深一點點。
Color boardNow(ApPalette p, Color base) => Color.lerp(base, p.surface2, .45)!;

/// 一列。名稱留在左邊不動，數字在它下面左右滑過。
class BoardRowView extends StatelessWidget {
  const BoardRowView({
    super.key,
    required this.row,
    required this.data,
    required this.sizes,
    required this.scroll,
    required this.open,
    required this.onToggle,
    required this.onOpen,
  });

  final BoardRow row;
  final BoardTableData data;
  final BoardSizes sizes;
  final ScrollController scroll;
  final bool open;
  final VoidCallback onToggle, onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final head = row.strong || row.kind == BoardRowKind.ratio;
    final color = head ? Color.lerp(p.surface, p.surface2, .62)! : p.surface;
    return Container(
      color: color,
      // 線畫在最上面，才不會被名稱和本月的底色蓋住。
      foregroundDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: IntrinsicHeight(
        // 右到左排，名稱才會最後畫，蓋在滑過去的數字上面。
        child: Row(
          textDirection: TextDirection.rtl,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _numbers(p, color)),
            AnimatedBuilder(
              animation: scroll,
              builder: (context, child) => Transform.translate(
                offset: Offset(
                  scroll.hasClients
                      ? scroll.offset
                      : scroll.initialScrollOffset,
                  0,
                ),
                child: child,
              ),
              child: SizedBox(width: sizes.name, child: _name(p, color)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _name(ApPalette p, Color color) {
    final text = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          row.name,
          style: sizes.style.copyWith(
            fontSize: 14,
            fontWeight: row.strong
                ? FontWeight.w700
                : row.kind == BoardRowKind.ratio
                ? FontWeight.w500
                : null,
            color: row.kind == BoardRowKind.child ? p.text2 : p.text,
          ),
        ),
        if (row.detail case final detail?)
          Text(detail, style: ApType.tiny.copyWith(color: p.text2)),
      ],
    );
    final indent = switch (row.kind) {
      BoardRowKind.group => row.expandable ? 8.0 : 34.0,
      BoardRowKind.child => 42.0,
      _ => 16.0,
    };
    final body = Container(
      constraints: const BoxConstraints(minHeight: ApLayout.touch),
      padding: EdgeInsets.fromLTRB(indent, 6, 4, 6),
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          if (row.expandable) ...[
            RotatedBox(
              quarterTurns: open ? 0 : 3,
              child: Icon(ApIcons.chevronDown, size: 18, color: p.text3),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(child: text),
        ],
      ),
    );
    return Material(
      color: color,
      // 不能展開的列，名稱和數字按下去是同一件事，報讀軟體只念數字那一個。
      child: row.expandable
          ? MergeSemantics(
              child: Semantics(
                button: true,
                expanded: open,
                child: InkWell(onTap: onToggle, child: body),
              ),
            )
          : ExcludeSemantics(
              child: InkWell(onTap: onOpen, child: body),
            ),
    );
  }

  Widget _numbers(ApPalette p, Color color) {
    final weight = row.strong ? FontWeight.w700 : FontWeight.w400;
    final income = row.kind == BoardRowKind.section && row.line?.id == 'income';
    Widget cell(int index, String text, {FontWeight? bold, Color? tint}) =>
        Container(
          width: sizes.cells[index],
          color: index == data.last ? boardNow(p, color) : null,
          alignment: Alignment.centerRight,
          padding: EdgeInsets.only(right: boardPad(sizes, index)),
          child: Text(
            text,
            maxLines: 1,
            softWrap: false,
            style: sizes.style.copyWith(
              fontWeight: bold ?? weight,
              color:
                  tint ?? (row.kind == BoardRowKind.child ? p.text2 : p.text),
            ),
          ),
        );
    final tint = income ? p.income : null;
    return Semantics(
      button: true,
      label: _spoken(),
      onTap: onOpen,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onOpen,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var month = 0; month < 12; month++)
                cell(month, row.month(month), tint: tint),
              cell(
                12,
                row.totalText,
                tint: tint,
                bold: row.strong ? null : FontWeight.w600,
              ),
              cell(13, row.ratioCell, bold: FontWeight.w400, tint: p.text2),
            ],
          ),
        ),
      ),
    );
  }

  /// 「餐飲，12月 9,194，合計 114,779，占比 25%」。其他月份按下去就有。
  String _spoken() {
    String say(String text) =>
        text.replaceAll(hiddenAmount, trKey('uiAppAmountHidden'));
    final now = row.month(data.last);
    return [
      row.name,
      ?row.detail,
      '${data.monthName(data.last)} ${now.isEmpty ? '0' : say(now)}',
      if (row.totalText.isNotEmpty) '${data.totalName} ${say(row.totalText)}',
      if (row.ratioCell.isNotEmpty) '${data.ratioName} ${row.ratioCell}',
    ].join('，');
  }
}
