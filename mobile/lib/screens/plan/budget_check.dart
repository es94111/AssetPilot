import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'budget_plan.dart';
import 'plan_widgets.dart';

/// 第三步：會改哪些、合計多少、和平均收入比。
class BudgetCheckStep extends StatelessWidget {
  const BudgetCheckStep({super.key, required this.plan, required this.name});

  final BudgetPlan plan;
  final String Function(String id) name;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final changes = plan.changes;
    final total =
        plan.total.amount.value ??
        (plan.withCategories ? plan.categorySum : null);
    final income = plan.history.income;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                trKey(
                  plan.total.amount.value == null
                      ? 'uiAppPlanSum'
                      : 'uiAppHomeCalcBudget',
                ),
                style: ApType.body.copyWith(color: p.text2),
              ),
              ApMoney(
                total ?? 0,
                symbol: true,
                style: ApType.amountLarge,
                fit: true,
              ),
              if (income != null && income > 0) ...[
                const SizedBox(height: 4),
                PlanFact(trKey('uiAppPlanIncome'), ApMoney(income.round())),
                if (total != null && total < income)
                  PlanFact(
                    trKey('uiAppPlanCanSave'),
                    ApMoney((income - total).round()),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (changes.isEmpty)
          ApCard(
            child: Text(
              trKey('uiAppPlanNoChange'),
              style: ApType.body.copyWith(color: p.text2),
            ),
          )
        else
          ApCard.rows(
            header: ApCardHeader(
              title: trKey('uiAppPlanChanges', {'count': changes.length}),
            ),
            dividerInset: 16,
            rows: [
              for (final change in changes)
                ApRow(
                  title: name(change.categoryId),
                  subtitle: change.amount == null
                      ? trKey('uiAppPlanWillDelete')
                      : change.before == null
                      ? trKey('uiAppPlanNew')
                      : trKey('uiAppPlanFrom', {
                          'amount': planMoney(change.before!),
                        }),
                  amount: ApMoney(change.amount ?? change.before!),
                ),
            ],
          ),
        const SizedBox(height: 12),
        Text(
          trKey('uiAppPlanOnlyThisMonth', {'month': plan.data.month.month}),
          style: ApType.body.copyWith(color: p.text2),
        ),
      ],
    );
  }
}
