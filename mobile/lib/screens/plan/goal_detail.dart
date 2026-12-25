import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'goal_form.dart';
import 'goal_rows.dart';
import 'goals_source.dart';
import 'loan_math.dart';
import 'plan_amount.dart';
import 'plan_dates.dart';
import 'plan_detail.dart';
import 'plan_form.dart';
import 'plan_models.dart';
import 'plan_save.dart';
import 'plan_widgets.dart';
import 'plan_words.dart';

/// 一個儲蓄目標：還差多少、照現在的速度什麼時候達成、每月多存一點會提早多久。
class GoalDetail extends StatelessWidget {
  const GoalDetail({super.key, required this.source, required this.id});

  final GoalsSource source;
  final String id;

  @override
  Widget build(BuildContext context) => PlanDetail<Goal>(
    source: source,
    find: (book) => book.goal(id),
    name: (goal) => goal.name,
    form: (book, goal) => GoalFormScreen(refs: book.refs, existing: goal),
    deleteTitle: (goal) => trKey('uiAppPlanDeleteGoal', {
      'name': goal.name,
      'amount': planMoney(goal.target),
    }),
    deleteBody: trKey('uiAppPlanDeleteGoalBody'),
    onDelete: (goal) => planDelete(goalTable, goal),
    slivers: (context, book, goal) => [
      SliverToBoxAdapter(
        child: _Head(goal: goal, today: book.today),
      ),
      SliverToBoxAdapter(
        child: _Facts(book: book, goal: goal),
      ),
      if (!goal.achieved && goal.remaining > 0 && !goal.unlinked)
        SliverToBoxAdapter(
          child: _Trial(
            key: ValueKey('${goal.id}-${goal.updatedAt}'),
            goal: goal,
            today: book.today,
          ),
        ),
    ],
  );
}

class _Head extends StatelessWidget {
  const _Head({required this.goal, required this.today});

  final Goal goal;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            trKey(goal.achieved ? 'uiAppPlanSaved' : 'uiAppPlanGoalLeft'),
            style: ApType.row.copyWith(fontWeight: FontWeight.w600),
          ),
          ApMoney.hero(goal.achieved ? goal.saved : goal.remaining),
          const SizedBox(height: 8),
          PlanProgress(value: goal.percent / 100, height: 12),
          const SizedBox(height: 6),
          PlanText(
            () => trKey('uiAppPlanGoalOf', {
              'saved': planMoney(goal.saved),
              'target': planMoney(goal.target),
              'percent': goal.percent.floor(),
            }),
            style: ApType.body.copyWith(color: p.text2),
          ),
          const SizedBox(height: 8),
          PlanText(
            () => goalLine(goal, today),
            style: ApType.row.copyWith(fontWeight: FontWeight.w600),
          ),
          ValueListenableBuilder(
            valueListenable: amountsHidden,
            builder: (context, _, _) => switch (goalWarning(goal, today)) {
              final warning? => Padding(
                padding: const EdgeInsets.only(top: 4),
                child: PlanNotice(warning),
              ),
              null => const SizedBox.shrink(),
            },
          ),
        ],
      ),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.book, required this.goal});

  final GoalsBook book;
  final Goal goal;

  @override
  Widget build(BuildContext context) {
    final today = book.today;
    final target = goal.targetDate, finish = goal.finish(today);
    final pace = goal.pace(today);
    final account = book.refs.accountName(goal.accountId);
    final category = book.refs.categoryPath(goal.categoryId);
    final missing = trKey('uiAppPlanMissing');
    return ApCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          if (target != null)
            PlanFact(
              trKey('featuresGoalsTargetDateLabel'),
              Text(
                goal.achieved
                    ? planDay(target, today)
                    : '${planDay(target, today)}（${planAway(target, today)}）',
              ),
            ),
          if (!goal.achieved && !goal.unlinked) ...[
            PlanFact(
              trKey('uiAppPlanPace'),
              pace == null
                  ? Text(trKey('uiAppPlanPaceSoon'))
                  : pace <= 0
                  ? Text(
                      trKey(
                        goal.saved > 0 ? 'uiGoalsPaceFlat' : 'uiGoalsPaceNone',
                      ),
                    )
                  : PlanText(
                      () => trKey('uiAppPlanPerMonth', {
                        'amount': planMoney(pace.round()),
                      }),
                    ),
            ),
            if (pace != null && pace > 0)
              PlanFact(
                trKey('uiAppPlanAtThisPace'),
                Text(
                  finish == null
                      ? trKey('uiAppPlanNever')
                      : trKey('uiAppPlanReach', {
                          'date': planMonth(finish, today),
                        }),
                ),
              ),
          ],
          PlanFact(
            trKey('uiAppPlanLink'),
            Text(
              goal.accountId.isNotEmpty
                  ? trKey('featuresGoalsLinkAccount', {
                      'name': account.isEmpty ? missing : account,
                    })
                  : goal.categoryId.isNotEmpty
                  ? trKey('featuresGoalsLinkCategory', {
                      'name': category.isEmpty ? missing : category,
                    })
                  : trKey('featuresGoalsLinkNone'),
            ),
          ),
        ],
      ),
    );
  }
}

/// 試算：每個月存這麼多，什麼時候存到。只是算給你看，不會存起來。
class _Trial extends StatefulWidget {
  const _Trial({super.key, required this.goal, required this.today});

  final Goal goal;
  final DateTime today;

  @override
  State<_Trial> createState() => _TrialState();
}

class _TrialState extends State<_Trial> {
  static const _step = 500;

  /// 從現在的速度開始；還看不出速度時，從來得及的金額開始。
  late num _monthly = () {
    final pace = widget.goal.pace(widget.today) ?? 0;
    final from = pace >= _step ? pace : widget.goal.monthly ?? _step;
    return (from / _step).ceil() * _step;
  }();

  Future<void> _type() async {
    final value = await pickAmount(
      context,
      title: trKey('uiAppPlanTrialTitle'),
      value: _monthly,
      saveLabel: trKey('uiAppDone'),
    );
    if (value != null && mounted) setState(() => _monthly = value);
  }

  String get _result {
    final goal = widget.goal, today = widget.today;
    final months = monthsToReach(goal.remaining, _monthly);
    if (months == null) return trKey('uiAppPlanNever');
    final at = addMonths(today, months);
    final reach = trKey('uiAppPlanReach', {'date': planMonth(at, today)});
    final target = goal.targetDate;
    if (target == null || goal.daysLeft <= 0) return reach;
    final gap = (target.year - at.year) * 12 + target.month - at.month;
    return '$reach，${gap == 0
        ? trKey('uiAppPlanOnTime')
        : gap > 0
        ? trKey('uiAppPlanEarlier', {'months': gap})
        : trKey('uiAppPlanLaterThan', {'months': -gap})}';
  }

  @override
  Widget build(BuildContext context) => ApCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(trKey('uiAppPlanTrialTitle'), style: ApType.section),
        const SizedBox(height: 8),
        PlanStepper(
          value: _monthly,
          step: _step,
          least: _step,
          onChanged: (value) => setState(() => _monthly = value),
          onType: _type,
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            _result,
            textAlign: TextAlign.center,
            style: ApType.row.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          trKey('uiAppPlanTrialNote'),
          textAlign: TextAlign.center,
          style: ApType.sub.copyWith(color: context.ap.text2),
        ),
      ],
    ),
  );
}
