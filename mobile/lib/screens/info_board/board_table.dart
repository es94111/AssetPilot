import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'board_row_view.dart';
import 'board_rows.dart';

/// 一張年度表：第一欄固定，十二個月加合計左右滑，往下捲時月份停在最上面。
///
/// 寬度夠時整張表直接看得到。一打開就停在最近的月份。按數字看那一列十二個月的明細。
/// 放在 `CustomScrollView` 裡。
class BoardTable extends StatefulWidget {
  const BoardTable({
    super.key,
    required this.data,
    required this.width,
    required this.onOpen,
  });

  final BoardTableData data;

  /// 卡片的寬度。
  final double width;
  final ValueChanged<BoardRow> onOpen;

  @override
  State<BoardTable> createState() => _BoardTableState();
}

class _BoardTableState extends State<BoardTable> {
  final _open = <String>{};
  ScrollController? _scroll;

  /// 自己滑過以後就不再移動。
  bool _touched = false;

  BoardTableData get _data => widget.data;

  @override
  void didUpdateWidget(BoardTable old) {
    super.didUpdateWidget(old);
    if (old.width != widget.width && !_touched) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final scroll = _scroll;
        if (!mounted || scroll == null || !scroll.hasClients) return;
        scroll.jumpTo(
          _start(_measure()).clamp(0, scroll.position.maxScrollExtent),
        );
      });
    }
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  void _toggle(String id) => setState(() {
    if (!_open.remove(id)) _open.add(id);
  });

  // ── 欄寬 ─────────────────────────────────────────────────────

  BoardSizes _measure() {
    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(context).style;
    // 沒展開的也算進去，展開時欄寬才不會變。
    final rows = _data.visible(_data.groups);
    double widest(Iterable<String> texts, TextStyle style) {
      // 數字一樣寬，字數最多的就是最寬的，不用每個都量。
      final long = texts.fold('', (a, b) => b.length > a.length ? b : a);
      final painter = TextPainter(
        text: TextSpan(text: long, style: base.merge(style)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final wide = widget.width >= 560;
    final factor = scaler.scale(16) / 16;
    final name = wide
        ? 168 * factor.clamp(1, 1.4).toDouble()
        : math.min(116 * factor, widget.width * .42);
    BoardSizes at(double font, double gap) {
      final style = ApType.body.copyWith(fontSize: font, height: 20 / 14);
      final bold = style.copyWith(fontWeight: FontWeight.w700);
      double column(String head, String Function(BoardRow row) text) =>
          math.max(
            widest([head], ApType.tiny.copyWith(fontWeight: FontWeight.w700)),
            widest(rows.map(text), bold),
          ) +
          gap * 2;
      return BoardSizes(name, [
        for (var month = 0; month < 12; month++)
          column(_data.monthHead(month), (row) => row.month(month)),
        column(_data.totalName, (row) => row.totalText),
        column(_data.ratioName, (row) => row.ratioCell) + 6,
      ], style);
    }

    var sizes = at(14, wide ? 9 : 6);
    // 平板差一點就放得下時，字和間隔小一點，整張表直接看得到。
    if (wide && sizes.total > widget.width) {
      for (final (font, gap) in [(13.0, 6.0), (12.0, 4.0)]) {
        final smaller = at(font, gap);
        if (smaller.total > widget.width) continue;
        sizes = smaller;
        break;
      }
    }
    final room = widget.width - sizes.name;
    // 一打開看得到的是哪幾欄：全部放得下就是全部，不然從最後一欄往前數。
    final end = sizes.total <= widget.width || _toTotal ? 13 : _data.last;
    var first = end, used = sizes.cells[end];
    while (first > 0 && used + sizes.cells[first - 1] <= room) {
      used += sizes.cells[--first];
    }
    // 剩下的寬度分給這幾欄，名稱旁邊才不會露出半個數字，看成別的金額。
    final spare = math.max(0.0, room - used) / (end - first + 1);
    return BoardSizes(sizes.name, [
      for (final (i, width) in sizes.cells.indexed)
        i >= first && i <= end ? width + spare : width,
    ], sizes.style);
  }

  /// 寬的畫面已經有大半年時，一打開直接看到合計。
  bool get _toTotal => widget.width > 640 && _data.last > 5;

  /// 一打開停在哪裡。手機讓最近的月份在最右邊。
  double _start(BoardSizes sizes) {
    final most = math.max(0.0, sizes.total - widget.width);
    return _toTotal
        ? most
        : (sizes.endOf(_data.last) - widget.width).clamp(0.0, most);
  }

  // ── 畫面 ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final sizes = _measure();
    final scroll = _scroll ??= ScrollController(
      initialScrollOffset: _start(sizes),
    );
    final rows = _data.visible(_open);
    const radius = Radius.circular(ApCorner.card);
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: const BorderRadius.all(radius),
        border: dark ? Border.all(color: p.line) : null,
        boxShadow: dark ? null : ApShadow.card,
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(child: _title(p)),
          PinnedHeaderSliver(child: _head(p, sizes, scroll)),
          SliverToBoxAdapter(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(bottom: radius),
              child: NotificationListener<ScrollStartNotification>(
                onNotification: (start) {
                  if (start.dragDetails != null) _touched = true;
                  return false;
                },
                child: SingleChildScrollView(
                  key: ValueKey('board-scroll-${_data.title}'),
                  controller: scroll,
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  child: SizedBox(
                    width: math.max(sizes.total, widget.width),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final row in rows)
                          BoardRowView(
                            key: ValueKey('board-${row.id}'),
                            row: row,
                            data: _data,
                            sizes: sizes,
                            scroll: scroll,
                            open: _open.contains(row.id),
                            onToggle: () => _toggle(row.id),
                            onOpen: () => widget.onOpen(row),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _title(ApPalette p) {
    final groups = _data.groups;
    final all = groups.isNotEmpty && groups.every(_open.contains);
    final small = ApType.sub.copyWith(color: p.text2);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                label: _data.label,
                excludeSemantics: true,
                child: Text(_data.title, style: ApType.section),
              ),
              if (groups.isNotEmpty)
                ApButton.text(
                  label: trKey(all ? 'uiBoardCollapse' : 'uiBoardExpand'),
                  onPressed: () => setState(() {
                    all ? _open.removeAll(groups) : _open.addAll(groups);
                  }),
                ),
            ],
          ),
          if (_data.note case final note?)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(note, style: small),
            ),
          if (_data.warning case final warning?)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 4, right: 10),
                child: Text(warning, style: small),
              ),
            ),
        ],
      ),
    );
  }

  /// 月份那一列，停在畫面最上面，左右跟著下面的數字走。報讀軟體在每一列都會聽到
  /// 月份，不用再念一次。
  Widget _head(ApPalette p, BoardSizes sizes, ScrollController scroll) {
    final style = ApType.tiny.copyWith(fontWeight: FontWeight.w600);
    Widget cell(int index, String text) => Container(
      width: sizes.cells[index],
      color: index == _data.last ? boardNow(p, p.surface) : p.surface,
      padding: EdgeInsets.only(
        right: boardPad(sizes, index),
        top: 9,
        bottom: 9,
      ),
      child: Text(
        text,
        textAlign: TextAlign.end,
        maxLines: 1,
        softWrap: false,
        style: style.copyWith(color: index == _data.last ? p.text : p.text2),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        color: p.surface,
        foregroundDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: p.line)),
        ),
        child: ClipRect(
          child: Row(
            children: [
              Container(
                width: sizes.name,
                padding: const EdgeInsets.only(left: 16, top: 9, bottom: 9),
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: p.line)),
                ),
                child: Text(
                  trKey('uiChartItem'),
                  maxLines: 1,
                  style: style.copyWith(color: p.text2),
                ),
              ),
              Expanded(
                child: ClipRect(
                  child: AnimatedBuilder(
                    animation: scroll,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(
                        scroll.hasClients
                            ? -scroll.offset
                            : -scroll.initialScrollOffset,
                        0,
                      ),
                      child: child,
                    ),
                    // 只是用來放得下比畫面寬的內容，位置由上面的位移決定。
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: const NeverScrollableScrollPhysics(),
                      clipBehavior: Clip.none,
                      primary: false,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var month = 0; month < 12; month++)
                            cell(month, _data.monthHead(month)),
                          cell(12, _data.totalName),
                          cell(13, _data.ratioName),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
