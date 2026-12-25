import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'budget_math.dart';
import 'budget_rows.dart';
import 'budget_source.dart';
import 'plan_widgets.dart';

enum BudgetLineAction { adjust, transactions, delete }

/// 一個分類的預算：還剩多少、平均一天、和上月同期比，以及可以做的事。
Future<BudgetLineAction?> showBudgetLine(
  BuildContext context, {
  required BudgetMonth data,
  required BudgetLine line,
  required bool readOnly,
}) => apShowSheet<BudgetLineAction>(
  context,
  title: budgetName(line),
  builder: (context) => _Line(data: data, line: line, readOnly: readOnly),
);

class _Line extends StatelessWidget {
  const _Line({required this.data, required this.line, required this.readOnly});

  final BudgetMonth data;
  final BudgetLine line;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final home = data.home;
    final budget = line.budget;
    final left = budget.left - line.dueAmount;
    final perDay = home.current && home.daysLeft > 0
        ? (left / home.daysLeft / 10).round() * 10
        : 0;
    final before = home.expenseCategories
        .where((c) => c.id == budget.categoryId)
        .firstOrNull
        ?.previous;
    void done(BudgetLineAction action) => Navigator.pop(context, action);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlanText(
            () => budgetLeft(line, current: home.current),
            style: ApType.amountMid.copyWith(
              color: line.pace == BudgetPace.over ? p.warn : p.text,
            ),
          ),
          const SizedBox(height: 4),
          BudgetLineBar(line),
          if (line.pace != BudgetPace.over)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: PlanText(
                () => budgetPace(line),
                style: ApType.body.copyWith(
                  color: line.warn ? p.warn : p.text2,
                ),
              ),
            ),
          const SizedBox(height: 8),
          PlanFact(trKey('uiAppPlanFactBudget'), ApMoney(budget.amount)),
          PlanFact(trKey('uiAppPlanFactSpent'), ApMoney(budget.used)),
          if (line.pace == BudgetPace.over)
            PlanFact(trKey('uiAppPlanFactPercent'), Text('${line.percent}%')),
          if (line.dueAmount > 0)
            PlanFact(trKey('uiAppPlanFactDue'), ApMoney(line.dueAmount)),
          if (perDay > 0 && line.pace != BudgetPace.fixed)
            PlanFact(
              trKey('uiAppPlanFactPerDay', {'days': home.daysLeft}),
              PlanText(
                () => trKey('uiAppPlanAbout', {'amount': planMoney(perDay)}),
              ),
            ),
          if (before != null)
            PlanFact(
              trKey(
                home.current ? 'uiAppPlanFactBefore' : 'uiAppPlanFactPrevious',
              ),
              ApMoney(before),
            ),
          const SizedBox(height: 12),
          if (!readOnly) ...[
            ApButton(
              label: trKey('uiAppPlanAdjust'),
              large: true,
              onPressed: () => done(BudgetLineAction.adjust),
            ),
            const SizedBox(height: 8),
          ],
          ApButton.outline(
            label: trKey('uiAppPlanSeeTransactions'),
            onPressed: () => done(BudgetLineAction.transactions),
          ),
          if (!readOnly) ...[
            const SizedBox(height: 8),
            ApButton.danger(
              label: trKey('uiAppPlanDeleteThis'),
              onPressed: () => done(BudgetLineAction.delete),
            ),
          ],
        ],
      ),
    );
  }
}
