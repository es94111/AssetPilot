import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'plan_form.dart';
import 'plan_models.dart';
import 'plan_widgets.dart';
import 'plan_words.dart';

/// 目標現在怎麼樣，用一句話說：每月要存多少，或為什麼算不出來。
String goalLine(Goal goal, DateTime today) {
  final date = goal.targetDate;
  final day = date == null ? '' : planDay(date, today);
  if (goal.achieved) return trKey('uiAppPlanGoalDone');
  if (goal.unlinked) return trKey('uiAppPlanGoalUnlinked');
  if (goal.monthly case final monthly? when date != null) {
    return goal.daysLeft < 31
        ? trKey('uiAppPlanGoalLastMonth', {
            'amount': planMoney(goal.remaining),
            'date': day,
          })
        : trKey('uiAppPlanGoalMonthly', {
            'amount': planMoney(monthly),
            'date': planMonth(date, today),
          });
  }
  return trKey('uiAppPlanGoalPast', {
    'date': day,
    'amount': planMoney(goal.remaining),
  });
}

/// 落後的提醒。沒有落後時是 null。
String? goalWarning(Goal goal, DateTime today) => !goal.lagging || goal.unlinked
    ? null
    : goal.monthsLate(today) > 0
    ? trKey('uiAppPlanGoalLate', {'months': goal.monthsLate(today)})
    : trKey('uiAppPlanGoalBehind', {'amount': planMoney(goal.shortfall)});

/// 照現在的速度什麼時候存到，說法和網頁相同。達成或沒有連結時是 null。
String? goalPace(Goal goal, DateTime today) {
  if (goal.achieved || goal.unlinked) return null;
  final pace = goal.pace(today);
  final target = goal.targetDate, finish = goal.finish(today);
  final what = pace == null
      ? trKey('uiGoalsPaceSoon')
      : pace <= 0
      ? trKey(goal.saved > 0 ? 'uiGoalsPaceFlat' : 'uiGoalsPaceNone')
      : finish == null
      ? trKey('uiGoalsPaceFar')
      : trKey('uiGoalsFinish', {'month': planMonth(finish, today)});
  // 會晚幾個月由下面的提醒寫，不說兩次。
  final gap = finish == null || target == null || goal.monthsLate(today) > 0
      ? null
      : (finish.year - target.year) * 12 + finish.month - target.month;
  return trKey('uiAppPlanPaceLine', {
    'what': [
      what,
      if (gap != null)
        gap == 0
            ? trKey('uiGoalsOnTime')
            : gap < 0
            ? trKey('uiAppPlanEarlier', {'months': -gap})
            : trKey('uiAppPlanLaterThan', {'months': gap}),
    ].join('・'),
  });
}

/// `已存 45,000／60,000`，已存的數字比較大。
class GoalSaved extends StatelessWidget {
  const GoalSaved(this.goal, {super.key});

  final Goal goal;

  @override
  Widget build(BuildContext context) {
    final small = ApType.body.copyWith(color: context.ap.text2);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 6, bottom: 2),
          child: Text(trKey('uiAppPlanSaved'), style: small),
        ),
        ApMoney(goal.saved, style: ApType.title),
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('／', style: small),
              ApMoney(goal.target, style: small),
            ],
          ),
        ),
      ],
    );
  }
}

class GoalRow extends StatelessWidget {
  const GoalRow({
    super.key,
    required this.goal,
    required this.today,
    required this.onTap,
  });

  final Goal goal;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Row(
    onTap: onTap,
    name: goal.name,
    end: Text(
      '${goal.percent.floor()}%',
      style: ApType.row.copyWith(fontWeight: FontWeight.w600),
    ),
    picture: goal.achieved,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 12,
        children: [
          GoalSaved(goal),
          if (!goal.achieved)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: PlanText(
                () => trKey('uiGoalsRemaining', {
                  'amount': planMoney(goal.remaining),
                }),
                style: ApType.body.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
      const SizedBox(height: 6),
      PlanProgress(value: goal.percent / 100),
      const SizedBox(height: 6),
      PlanText(
        () => goalLine(goal, today),
        style: ApType.body.copyWith(color: context.ap.text2),
      ),
      if (goalPace(goal, today) case final pace?)
        Text(pace, style: ApType.body.copyWith(color: context.ap.text2)),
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
  );
}

/// 貸款什麼時候還清。算不出來時說要調整。
String loanLead(Loan loan, DateTime today) => !loan.valid
    ? trKey('uiAppPlanLoanInvalid')
    : loan.done
    ? trKey('uiAppPlanLoanDone')
    : loan.finalDue == null
    ? ''
    : trKey('uiAppPlanLoanEnds', {'date': planMonth(loan.finalDue!, today)});

/// 日期到了幾期。伺服器沒有記實際的還款，所以不能寫「已還」。
String loanElapsed(Loan loan) => trKey('uiAppPlanLoanElapsed', {
  'elapsed': loan.elapsed,
  'periods': loan.periods,
});

class LoanRow extends StatelessWidget {
  const LoanRow({
    super.key,
    required this.loan,
    required this.today,
    required this.onTap,
  });

  final Loan loan;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final next = loan.nextDue;
    final sub = ApType.body.copyWith(color: p.text2);
    return _Row(
      onTap: onTap,
      name: loan.name,
      children: [
        if (!loan.valid)
          PlanNotice(loanLead(loan, today))
        else ...[
          Text(loanLead(loan, today), style: ApType.title),
          const SizedBox(height: 6),
          PlanProgress(value: loan.elapsed / loan.periods),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              if (!loan.done)
                PlanText(
                  () => trKey('uiAppPlanLoanLeft', {
                    'amount': planMoney(loan.balance.round()),
                  }),
                  style: sub,
                ),
              Text(loanElapsed(loan), style: sub),
            ],
          ),
          if (!loan.done && next != null)
            PlanText(
              () => trKey('uiAppPlanLoanNext', {
                'date': planSoon(next, today),
                'away': planAway(next, today),
                'amount': planMoney(loan.nextPayment.round()),
              }),
              style: ApType.body.copyWith(fontWeight: FontWeight.w600),
            ),
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.onTap,
    required this.name,
    required this.children,
    this.end,
    this.picture = false,
  });

  final VoidCallback onTap;
  final String name;
  final Widget? end;
  final List<Widget> children;

  /// 達成的目標才有角色圖。
  final bool picture;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              if (picture) ...[
                SvgPicture.asset(
                  'assets/brand/pilot.svg',
                  width: 64,
                  height: 64,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      children: [
                        Text(name, style: ApType.row),
                        ?end,
                      ],
                    ),
                    const SizedBox(height: 2),
                    ...children,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
