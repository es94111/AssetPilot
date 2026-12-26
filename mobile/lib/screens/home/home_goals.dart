import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_models.dart' show Goal;
import 'home_actions.dart';
import 'home_cards.dart';
import 'home_controller.dart';

/// 過期和落後的排前面，完成的排最後，同樣急的看日期。
List<Goal> homeGoalOrder(Iterable<Goal> goals) {
  int urgency(Goal goal) => goal.achieved
      ? 3
      : goal.overdue
      ? 0
      : goal.behind
      ? 1
      : 2;
  final far = DateTime(9999);
  return [...goals]..sort((a, b) {
    final first = urgency(a).compareTo(urgency(b));
    return first != 0
        ? first
        : (a.targetDate ?? far).compareTo(b.targetDate ?? far);
  });
}

/// 目標：最急的三個，還差多少、剩幾天。
class HomeGoalsCard extends StatelessWidget {
  const HomeGoalsCard({
    super.key,
    required this.readOnly,
    required this.hidden,
    required this.section,
    required this.onRetry,
    required this.actions,
  });

  static const _shown = 3;

  /// 檢視者不能新增。
  final bool readOnly;
  final bool hidden;
  final HomeSection<List<Goal>> section;
  final VoidCallback onRetry;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final data = section.data;
    return ApCard(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            padding: homeHeaderPadding,
            title: trKey('uiAppHomeGoals'),
            link: trKey('uiHomeGoalsLink'),
            onLink: actions.openGoals,
          ),
          if (data == null)
            section.failed
                ? HomeSectionFailed(onRetry: onRetry)
                : const HomeLoadingLines()
          else if (data.isEmpty)
            HomeEmptyLine(
              trKey('uiHomeGoalsEmpty'),
              action: readOnly ? null : trKey('uiHomeGoalsAdd'),
              onAction: actions.openGoals,
            )
          else ...[
            for (final goal in homeGoalOrder(data).take(_shown))
              _Goal(goal, hidden: hidden),
            if (data.length > _shown)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  trKey('uiHomeGoalsMore', {'count': data.length - _shown}),
                  style: ApType.sub.copyWith(color: context.ap.text2),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Goal extends StatelessWidget {
  const _Goal(this.goal, {required this.hidden});

  final Goal goal;
  final bool hidden;

  String _money(num v) => hidden ? hiddenAmount : formatMoney(v);

  String _status() {
    if (goal.achieved) return trKey('uiHomeGoalsDone');
    if (goal.overdue) {
      final date = goal.targetDate;
      return trKey('uiHomeGoalsOverdue', {
        'date': date == null ? '' : '${date.year}/${date.month}/${date.day}',
      });
    }
    return goal.behind
        ? trKey('uiHomeGoalsBehind', {'amount': _money(goal.shortfall)})
        : trKey('uiHomeGoalsDays', {'days': goal.daysLeft});
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final small = ApType.sub.copyWith(color: p.text2);
    final late = !goal.achieved && (goal.overdue || goal.behind);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(goal.name, style: ApType.row),
                Text('${goal.percent.floor()}%', style: ApType.amountRow),
              ],
            ),
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(ApCorner.pill),
                child: LinearProgressIndicator(
                  value: (goal.percent / 100).clamp(0, 1).toDouble(),
                  minHeight: 10,
                  color: p.text,
                  backgroundColor: p.surface2,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(
                  goal.achieved
                      ? ''
                      : trKey('uiHomeGoalsLeft', {
                          'amount': _money(goal.remaining),
                        }),
                  style: small,
                ),
                Text(
                  _status(),
                  style: late
                      ? small.copyWith(
                          color: p.warn,
                          fontWeight: FontWeight.w500,
                        )
                      : small,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
