import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../reports/report_model.dart' show dayOf;
import 'calendar_model.dart';
import 'calendar_words.dart';

/// 每一級混進多少支出圖的顏色，和網頁相同。
const _heat = [.09, .18, .28, .39, .51];

/// 一天的底色、外框與按鈕。裡面的內容由 [child] 決定。
class DayCell extends StatelessWidget {
  const DayCell({
    super.key,
    required this.day,
    required this.today,
    required this.selected,
    required this.inside,
    required this.onTap,
    required this.child,
  });

  final CalendarDay day;
  final String today;
  final bool selected, inside;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final later = day.date.compareTo(today) > 0;
    // 虛線：預計的，還沒發生。
    final dashed =
        !selected && inside && day.level == 0 && day.planned.isNotEmpty;
    final radius = BorderRadius.circular(ApCorner.tag);
    final cell = Material(
      color: !inside
          ? Colors.transparent
          : day.level > 0
          ? Color.lerp(p.surface, p.expenseChart, _heat[day.level - 1])
          : later
          ? Colors.transparent
          : Color.lerp(p.surface, p.surface2, .55),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: selected
            ? BorderSide(color: p.accent, width: 2)
            : inside && later && day.level == 0 && !dashed
            ? BorderSide(color: p.line)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: DefaultTextStyle.merge(
          style: TextStyle(color: inside ? p.text : p.text3),
          child: child,
        ),
      ),
    );
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: speakDay(day, today),
      onTap: onTap,
      excludeSemantics: true,
      child: dashed
          ? CustomPaint(foregroundPainter: _Dashed(p.lineStrong), child: cell)
          : cell,
    );
  }
}

/// 虛線的圓角外框。
class _Dashed extends CustomPainter {
  const _Dashed(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.75),
          const Radius.circular(ApCorner.tag),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in outline.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 7) {
        canvas.drawPath(metric.extractPath(at, at + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => old.color != color;
}

/// 和分類圖示一樣大的虛線框，用在預計與股利。
class DashedBadge extends StatelessWidget {
  const DashedBadge(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _Dashed(context.ap.lineStrong),
    child: SizedBox.square(
      dimension: 40,
      child: Icon(icon, size: 22, color: context.ap.text2),
    ),
  );
}

/// 幾號。今天是深底白字。
class _Date extends StatelessWidget {
  const _Date(this.day, this.today, this.style);

  final CalendarDay day;
  final String today;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final text = Text(
      '${dayOf(day.date).day}',
      maxLines: 1,
      softWrap: false,
      style: style.copyWith(
        fontWeight: FontWeight.w600,
        color: day.date == today ? p.surface : null,
      ),
    );
    if (day.date != today) return text;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.text,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: text,
      ),
    );
  }
}

/// ↻ 有固定收支要入帳，$ 有股利。
class _Marks extends StatelessWidget {
  const _Marks(this.day, this.size);

  final CalendarDay day;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icons = [
      if (day.planned.isNotEmpty) ApIcons.repeat,
      if (day.dividends.isNotEmpty) ApIcons.circleDollarSign,
    ];
    // 空的 Row 有間隔時，量高度會算出負的寬度。
    if (icons.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        for (final icon in icons)
          Icon(icon, size: size, color: context.ap.text2),
      ],
    );
  }
}

/// 支出、收入、預計，一種一行。
List<Widget> _sums(
  BuildContext context,
  CalendarDay day,
  double room,
  TextStyle style,
) {
  final p = context.ap;
  final scaler = MediaQuery.textScalerOf(context);
  final base = DefaultTextStyle.of(context).style.merge(style);
  Widget? line(num value, String sign, {Color? color, bool planned = false}) {
    if (value <= 0) return null;
    final text = fitMoney(value, sign, room, base, scaler);
    if (text == null) return null;
    return Text(
      text,
      maxLines: 1,
      softWrap: false,
      style: style.copyWith(
        color: color,
        decoration: planned ? TextDecoration.underline : null,
        decorationStyle: planned ? TextDecorationStyle.dashed : null,
        decorationColor: planned ? p.text2 : null,
      ),
    );
  }

  return [
    ?line(day.expense, '−'),
    // 收入的藍字在深的格子上不夠清楚，改用一般文字色，仍然有「+」。
    ?line(day.income, '+', color: day.level > 2 ? null : p.income),
    ?line(day.plannedExpense, '−', color: p.text2, planned: true),
  ];
}

/// 手機的月曆格：日期、記號、金額由上到下置中。
class SmallDay extends StatelessWidget {
  const SmallDay(this.day, this.today, this.room, {super.key});

  final CalendarDay day;
  final String today;
  final double room;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 64),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(2, 5, 2, 6),
      child: Column(
        children: [
          _Date(day, today, ApType.sub),
          const SizedBox(height: 1),
          _Marks(day, 12),
          const Spacer(),
          ..._sums(
            context,
            day,
            room,
            ApType.tiny.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    ),
  );
}

/// 平板的月曆格：日期在左上，記號在右上，金額在下面。
class LargeDay extends StatelessWidget {
  const LargeDay(this.day, this.today, this.room, {super.key});

  final CalendarDay day;
  final String today;
  final double room;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 92),
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Date(day, today, ApType.body),
              const Spacer(),
              _Marks(day, 15),
            ],
          ),
          const Spacer(),
          ..._sums(
            context,
            day,
            room,
            ApType.sub.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    ),
  );
}

/// 週檢視：一天一列。
class WeekRow extends StatelessWidget {
  const WeekRow(this.day, this.today, {super.key});

  final CalendarDay day;
  final String today;

  String get _items {
    final events = day.events;
    if (events.isEmpty) return trKey('uiCalendarNoEvents');
    return [
          for (final event in events.take(3))
            event.kind == CalendarKind.recurring
                ? '${eventTitle(event)}（${trKey(day.date.compareTo(today) > 0 ? 'uiCalendarPlannedTag' : 'uiCalendarDueTag')}）'
                : eventTitle(event),
        ].join('、') +
        (events.length > 3
            ? trKey('uiCalendarAndMore', {'count': events.length})
            : '');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final scaler = MediaQuery.textScalerOf(context);
    final large = scaler.scale(16) >= 22;
    final text = Text(
      _items,
      style: ApType.body.copyWith(color: day.events.isEmpty ? p.text2 : null),
    );
    final sums = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: large
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: _sums(
        context,
        day,
        double.infinity,
        ApType.body.copyWith(fontWeight: FontWeight.w600),
      ),
    );
    final weekday = trKey('uiAppWeekdays')
        .split(',')[dayOf(day.date).weekday - 1];
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: scaler.scale(40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Date(day, today, ApType.row),
                  Text(weekday, style: ApType.tiny.copyWith(color: p.text2)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: large
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [text, sums],
                    )
                  : text,
            ),
            if (!large) ...[const SizedBox(width: 12), sums],
          ],
        ),
      ),
    );
  }
}
