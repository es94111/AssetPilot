import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'plan_dates.dart';
import 'plan_form.dart';
import 'plan_words.dart';

/// 照現在填的內容，接下來三次是哪幾天。開始日期在過去時先說會補記幾筆。
class RecurringPreview extends StatelessWidget {
  const RecurringPreview({
    super.key,
    required this.start,
    required this.frequency,
    required this.last,
    required this.today,
    this.paused = false,
  });

  final DateTime start;
  final String frequency;

  /// 已經入帳的最後一期。
  final DateTime? last;
  final DateTime today;
  final bool paused;

  /// 今天以前要補記的次數，和補完以後的三次。
  ({int behind, DateTime? from, List<DateTime> next}) get _plan {
    var date = last == null ? start : nextRun(last!, frequency, start);
    DateTime? from;
    var behind = 0;
    while (date.isBefore(today) && behind < 10000) {
      from ??= date;
      behind++;
      date = nextRun(date, frequency, start);
    }
    final next = <DateTime>[];
    while (next.length < 3) {
      next.add(date);
      date = nextRun(date, frequency, start);
    }
    return (behind: behind, from: from, next: next);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final plan = _plan;
    final monthEnd =
        (frequency == 'monthly' && start.day > 28) ||
        (frequency == 'yearly' && start.month == 2 && start.day == 29);
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(trKey('uiAppPlanNextThree'), style: ApType.section),
          if (paused) ...[
            const SizedBox(height: 4),
            Text(
              trKey('uiAppPlanPausedForm'),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ],
          const SizedBox(height: 4),
          for (final day in plan.next)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: MergeSemantics(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(
                      '${(frequency == 'yearly' ? planDay : planSoon)(day, today)}（${planWeekday(day)}）',
                      style: ApType.row,
                    ),
                    Text(
                      planAway(day, today),
                      style: ApType.body.copyWith(color: p.text2),
                    ),
                  ],
                ),
              ),
            ),
          if (monthEnd) ...[
            const SizedBox(height: 4),
            Text(
              trKey('uiAppPlanMonthEnd', {'day': start.day}),
              style: ApType.sub.copyWith(color: p.text2),
            ),
          ],
          if (plan.behind > 0 && !paused) ...[
            const SizedBox(height: 8),
            PlanNotice(
              trKey('uiAppPlanBackfill', {
                'date': planDay(plan.from!, today),
                'count': plan.behind,
              }),
            ),
          ],
        ],
      ),
    );
  }
}
