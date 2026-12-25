import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../reports/report_model.dart' show dayOf;
import 'calendar_model.dart';
import 'day_cell.dart';

/// 月：每格寫那天花多少，深淺和首頁的每日消費相同。
/// 週：一天一列，列出那天的項目。
class CalendarGrid extends StatelessWidget {
  const CalendarGrid({
    super.key,
    required this.days,
    required this.view,
    required this.today,
    required this.selected,
    required this.inside,
    required this.onSelect,
    required this.onMove,
  });

  final List<CalendarDay> days;
  final CalendarView view;
  final String today, selected;
  final bool Function(String date) inside;
  final ValueChanged<String> onSelect;

  /// 左右滑換到前後一段。
  final ValueChanged<int> onMove;

  static const _gap = 4.0;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: amountsHidden,
    builder: (context, _, _) => GestureDetector(
      onHorizontalDragEnd: (details) {
        final speed = details.primaryVelocity ?? 0;
        if (speed.abs() > 300) onMove(speed < 0 ? 1 : -1);
      },
      child: LayoutBuilder(builder: _build),
    ),
  );

  Widget _build(BuildContext context, BoxConstraints box) {
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final width = (box.maxWidth - _gap * 6) / 7;
    final small = width / scale < 76;
    Widget cell(CalendarDay day) => DayCell(
      key: ValueKey('day-${day.date}'),
      day: day,
      today: today,
      selected: day.date == selected,
      inside: inside(day.date),
      onTap: () => onSelect(day.date),
      child: view == CalendarView.week
          ? WeekRow(day, today)
          : small
          ? SmallDay(day, today, width - 4)
          : LargeDay(day, today, width - 16),
    );
    if (view == CalendarView.week) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, day) in days.indexed) ...[
            if (i > 0) const SizedBox(height: 6),
            cell(day),
          ],
        ],
      );
    }
    final names = trKey('uiAppWeekdays').split(',');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              spacing: _gap,
              children: [
                for (final day in days.take(7))
                  Expanded(
                    child: Text(
                      names[dayOf(day.date).weekday - 1].replaceFirst('週', ''),
                      textAlign: TextAlign.center,
                      style: ApType.tiny.copyWith(color: context.ap.text2),
                    ),
                  ),
              ],
            ),
          ),
        ),
        for (var row = 0; row < days.length; row += 7) ...[
          if (row > 0) const SizedBox(height: _gap),
          // 同一週的格子一樣高。
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _gap,
              children: [
                for (final day in days.skip(row).take(7))
                  Expanded(child: cell(day)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// 記號的說明，這段期間有才寫。
class CalendarLegend extends StatelessWidget {
  const CalendarLegend(this.days, {super.key});

  final List<CalendarDay> days;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final marks = [
      if (days.any((day) => day.planned.isNotEmpty))
        (ApIcons.repeat, trKey('uiCalendarLegendPlanned')),
      if (days.any((day) => day.dividends.isNotEmpty))
        (ApIcons.circleDollarSign, trKey('featuresCalendarDividend')),
    ];
    if (marks.isEmpty) return const SizedBox.shrink();
    // 每一格的報讀文字已經說了。
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            for (final (icon, text) in marks)
              Text.rich(
                TextSpan(
                  children: [
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Icon(icon, size: 15, color: p.text2),
                      ),
                    ),
                    TextSpan(text: text),
                  ],
                ),
                style: ApType.sub.copyWith(color: p.text2),
              ),
          ],
        ),
      ),
    );
  }
}
