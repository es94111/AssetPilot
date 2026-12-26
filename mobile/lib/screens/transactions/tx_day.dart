import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';

/// 依日期分組的清單：只建立畫面附近的日子，每一天又只建立看得到的列。
///
/// 其他日子用量過或估計的高度佔位。看過的日子記得實際高度，往回捲時不會跳動。
class TxDays extends StatefulWidget {
  const TxDays({
    super.key,
    required this.dates,
    required this.rowsOf,
    required this.builder,
  });

  final List<String> dates;

  /// 這一天有幾列，用來估計還沒看過的高度。
  final int Function(String date) rowsOf;
  final Widget Function(String date) builder;

  @override
  State<TxDays> createState() => _TxDaysState();
}

class _TxDaysState extends State<TxDays> {
  final _heights = <String, double>{};

  /// 捲動時同一天沿用同一個元件，不用每一格都重建。
  final _built = <String, Widget>{};
  double? _width;
  TextScaler? _scaler;

  @override
  void didUpdateWidget(TxDays old) {
    super.didUpdateWidget(old);
    _built.clear();
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        // 寬度或字級變了，量過的高度就不算數。
        if (_width != constraints.crossAxisExtent || _scaler != scaler) {
          _width = constraints.crossAxisExtent;
          _scaler = scaler;
          _heights.clear();
        }
        final row = scaler.scale(16) >= 22
            ? scaler.scale(76)
            : ApLayout.rowPhone;
        final start = constraints.scrollOffset + constraints.cacheOrigin;
        final end = start + constraints.remainingCacheExtent;
        var before = 0.0, after = 0.0, top = 0.0;
        final near = <Widget>[];
        for (final date in widget.dates) {
          final height =
              _heights[date] ??
              scaler.scale(20) + 24 + widget.rowsOf(date) * row;
          if (top + height < start) {
            before += height;
          } else if (top > end) {
            after += height;
          } else {
            near.add(
              _built[date] ??= _Measured(
                key: ValueKey(date),
                onExtent: (extent) => _heights[date] = extent,
                sliver: widget.builder(date),
              ),
            );
          }
          top += height;
        }
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              key: const ValueKey('before'),
              child: SizedBox(height: before),
            ),
            ...near,
            SliverToBoxAdapter(
              key: const ValueKey('after'),
              child: SizedBox(height: after),
            ),
          ],
        );
      },
    );
  }
}

/// 回報排版後的高度。
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({super.key, required this.onExtent, required Widget sliver})
    : super(child: sliver);

  final ValueChanged<double> onExtent;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasured(onExtent);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) =>
      renderObject.onExtent = onExtent;
}

class _RenderMeasured extends RenderProxySliver {
  _RenderMeasured(this.onExtent);

  ValueChanged<double> onExtent;

  @override
  void performLayout() {
    super.performLayout();
    if (geometry!.scrollOffsetCorrection == null) {
      onExtent(geometry!.scrollExtent);
    }
  }
}

/// 一天的交易：日期標題捲動時黏在頂端，下面一張卡，列捲到才建立。
class TxDay extends StatelessWidget {
  const TxDay({
    super.key,
    required this.date,
    required this.today,
    required this.expense,
    required this.count,
    required this.row,
  });

  final DateTime date;
  final DateTime today;

  /// 當日支出，沒有就是 null。
  final num? expense;
  final int count;
  final Widget Function(int index) row;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final scaler = MediaQuery.textScalerOf(context);
    return SliverMainAxisGroup(
      slivers: [
        SliverLayoutBuilder(
          builder: (context, constraints) {
            // 日期和當日支出放不進同一行時，金額換到第二行。
            final fits =
                expense == null ||
                _width(context, ApDateHeader.text(date, today)) +
                        _width(context, formatMoney(-expense!)) +
                        56 <
                    constraints.crossAxisExtent;
            return SliverPersistentHeader(
              pinned: true,
              delegate: _Header(
                height: scaler.scale(20) * (fits ? 1 : 2) + 16,
                background: p.bg,
                child: ApDateHeader(date: date, today: today, expense: expense),
              ),
            );
          },
        ),
        TxCard(count: count, row: row),
      ],
    );
  }
}

/// 裝交易的一張卡，列捲到才建立。
class TxCard extends StatelessWidget {
  const TxCard({super.key, required this.count, required this.row});

  final int count;
  final Widget Function(int index) row;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final dark = Theme.of(context).brightness == Brightness.dark;
    const corner = Radius.circular(ApCorner.card);
    const radius = BorderRadius.all(corner);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      sliver: DecoratedSliver(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: radius,
          boxShadow: dark ? null : ApShadow.card,
        ),
        sliver: DecoratedSliver(
          // 深色的細邊線要畫在列的上面，才不會被蓋住。
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: dark ? Border.all(color: p.line) : null,
          ),
          sliver: SliverList.builder(
            itemCount: count,
            itemBuilder: (context, index) {
              final first = index == 0, last = index == count - 1;
              final content = first
                  ? row(index)
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Divider(
                          height: 1,
                          color: p.line,
                          indent: 68,
                          endIndent: 16,
                        ),
                        row(index),
                      ],
                    );
              // 左滑時移開的部分不能跑到卡片外面。
              if (!first && !last) return ClipRect(child: content);
              return ClipRRect(
                borderRadius: BorderRadius.vertical(
                  top: first ? corner : Radius.zero,
                  bottom: last ? corner : Radius.zero,
                ),
                child: content,
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 日期標題那一行字有多寬。
double _width(BuildContext context, String text) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style
          .merge(ApType.body)
          .copyWith(fontSize: 14, fontWeight: FontWeight.w600),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

class _Header extends SliverPersistentHeaderDelegate {
  const _Header({
    required this.height,
    required this.background,
    required this.child,
  });

  /// 固定高度是 Flutter 的要求，跟著系統字級算。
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
  bool shouldRebuild(_Header old) =>
      old.height != height ||
      old.background != background ||
      old.child != child;
}
