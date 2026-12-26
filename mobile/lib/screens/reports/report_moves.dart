import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/chart_parts.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart';
import 'report_data.dart';
import 'report_model.dart';
import 'report_source.dart';
import 'report_words.dart';

/// 和上一段比，哪幾類差最多。算不準或沒有得比時整塊不出現。
List<ReportMove> reportMoves(ReportView view) {
  final comparison = view.data.comparison, aligned = view.aligned;
  if (comparison == null || aligned == null) return const [];
  return [
    for (final move in categoryMoves(aligned.categories, comparison))
      if (!noChange(move.change, view.currency)) move,
  ].take(5).toList();
}

class ReportMoves extends StatefulWidget {
  const ReportMoves(this.view, {super.key});

  final ReportView view;

  @override
  State<ReportMoves> createState() => _ReportMovesState();
}

class _ReportMovesState extends State<ReportMoves> {
  bool _table = false;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final view = widget.view;
    final moves = reportMoves(view);
    final than = thanText(view.range, view.data.comparison!, view.today);
    final expense = view.kind == ReportKind.expense;
    final up = moves.fold<num>(0, (most, m) => math.max(most, m.change));
    final down = moves.fold<num>(0, (most, m) => math.max(most, -m.change));
    return ApCard(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 12, 0),
            // 字放大時「看表格」換到下一行，不擠標題。
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    trKey(
                      expense
                          ? 'uiReportsMovesTitleExpense'
                          : 'uiReportsMovesTitleIncome',
                      {'than': afterWord(than)},
                    ),
                    style: ApType.section,
                  ),
                ),
                ApChartButton(
                  label: trKey(
                    _table ? 'uiChartShowChart' : 'uiChartShowTable',
                  ),
                  onTap: () => setState(() => _table = !_table),
                ),
              ],
            ),
          ),
          if (_table)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ValueListenableBuilder(
                valueListenable: amountsHidden,
                builder: (context, _, _) => ApChartTableView(
                  maxHeight: 480,
                  table: ApChartTable(
                    columns: [
                      trKey('uiChartItem'),
                      than,
                      trKey('uiChartNow'),
                      trKey('uiChartChange'),
                    ],
                    rows: [
                      for (final move in moves)
                        [
                          groupName(move.name),
                          planMoney(move.before, currency: view.currency),
                          planMoney(move.after, currency: view.currency),
                          deltaText(move.change, view.currency),
                        ],
                    ],
                  ),
                ),
              ),
            )
          else
            for (final move in moves)
              _MoveRow(
                move: move,
                currency: view.currency,
                zero: down / (up + down),
                size: move.change.abs() / (up + down),
                color: expense ? p.expenseChart : p.income,
              ),
        ],
      ),
    );
  }
}

/// 一類一列：名稱、多或少多少，下面的長條往右是變多、往左是變少。
class _MoveRow extends StatelessWidget {
  const _MoveRow({
    required this.move,
    required this.currency,
    required this.zero,
    required this.size,
    required this.color,
  });

  final ReportMove move;
  final String currency;

  /// 0 在哪裡、這一條多長，都是整個寬度的幾分之幾。
  final double zero, size;
  final Color color;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(groupName(move.name), style: ApType.body),
              PlanText(
                () => deltaText(move.change, currency),
                style: ApType.body.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 12,
            child: CustomPaint(
              painter: _MovePainter(
                zero: zero,
                size: size,
                more: move.change > 0,
                color: color,
                axis: context.ap.lineStrong,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// 變多是實色，變少是淡底加框線，不只靠左右分辨。
class _MovePainter extends CustomPainter {
  const _MovePainter({
    required this.zero,
    required this.size,
    required this.more,
    required this.color,
    required this.axis,
  });

  final double zero, size;
  final bool more;
  final Color color, axis;

  @override
  void paint(Canvas canvas, Size box) {
    final at = zero * box.width;
    final length = math.max(3.0, size * box.width);
    final rect = more
        ? Rect.fromLTRB(at, 0, math.min(at + length, box.width), box.height)
        : Rect.fromLTRB(math.max(at - length, 0), 0, at, box.height);
    const round = Radius.circular(4);
    final shape = RRect.fromRectAndCorners(
      rect,
      topLeft: more ? Radius.zero : round,
      bottomLeft: more ? Radius.zero : round,
      topRight: more ? round : Radius.zero,
      bottomRight: more ? round : Radius.zero,
    );
    if (more) {
      canvas.drawRRect(shape, Paint()..color = color);
    } else {
      canvas
        ..drawRRect(shape, Paint()..color = color.withValues(alpha: .16))
        ..drawRRect(
          shape.deflate(.75),
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
    }
    // 只有一個方向時，0 就在最邊邊，不用再畫一條線。
    if (zero > 0 && zero < 1) {
      canvas.drawRect(
        Rect.fromLTWH(at - .5, -2, 1, box.height + 4),
        Paint()..color = axis,
      );
    }
  }

  @override
  bool shouldRepaint(_MovePainter old) =>
      old.zero != zero ||
      old.size != size ||
      old.more != more ||
      old.color != color ||
      old.axis != axis;
}
