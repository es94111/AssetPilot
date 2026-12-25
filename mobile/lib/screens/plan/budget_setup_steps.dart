import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/amount_keypad.dart';
import 'budget_math.dart';
import 'budget_plan.dart';
import 'plan_widgets.dart';

/// 第一步：只設總額或加上分類，金額從哪裡帶入。
class BudgetScopeStep extends StatelessWidget {
  const BudgetScopeStep({
    super.key,
    required this.plan,
    required this.onChanged,
  });

  final BudgetPlan plan;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final months = plan.history.months.length;
    void basis(BudgetBasis? next) {
      onChanged();
      plan.setBasis(next);
    }

    void scope(bool categories) {
      onChanged();
      plan.setScope(categories);
    }

    PlanChoice from(BudgetBasis basis_, String title, String detail) =>
        PlanChoice(
          title: title,
          detail: detail,
          value: plan.preview(basis_),
          selected: plan.basis == basis_,
          onTap: () => basis(basis_),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApCard.rows(
          header: ApCardHeader(title: trKey('uiAppPlanScope')),
          dividerInset: 16,
          rows: [
            PlanChoice(
              title: trKey('uiAppPlanScopeTotal'),
              detail: trKey('uiAppPlanScopeTotalHint'),
              selected: !plan.withCategories,
              onTap: () => scope(false),
            ),
            PlanChoice(
              title: trKey('uiAppPlanScopeAll'),
              detail: trKey('uiAppPlanScopeAllHint'),
              selected: plan.withCategories,
              onTap: () => scope(true),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ApCard.rows(
          header: ApCardHeader(title: trKey('uiAppPlanBasis')),
          dividerInset: 16,
          rows: [
            if (plan.data.budgets.isNotEmpty)
              PlanChoice(
                title: trKey('uiAppPlanBasisNow'),
                detail: trKey('uiAppPlanBasisNowHint'),
                value: plan.total.before,
                selected: plan.basis == null,
                onTap: () => basis(null),
              ),
            if (months > 0) ...[
              from(
                BudgetBasis.usual,
                trKey('uiAppPlanBasisUsual'),
                trKey('uiAppPlanBasisUsualHint'),
              ),
              if (plan.history.lastRecorded)
                from(
                  BudgetBasis.lastMonth,
                  trKey('uiAppPlanBasisLast'),
                  trKey('uiAppPlanBasisLastHint'),
                ),
              from(
                BudgetBasis.average,
                trKey('uiAppPlanBasisAverage'),
                trKey('uiAppPlanBasisAverageHint'),
              ),
            ],
            PlanChoice(
              title: trKey('uiAppPlanBasisBlank'),
              detail: trKey('uiAppPlanBasisBlankHint'),
              selected: plan.basis == BudgetBasis.blank,
              onTap: () => basis(BudgetBasis.blank),
            ),
          ],
        ),
        if (months < 3)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              months == 0
                  ? trKey('uiAppPlanNoHistory')
                  : trKey('uiAppPlanShortHistory', {'count': months}),
              style: ApType.body.copyWith(color: context.ap.text2),
            ),
          ),
      ],
    );
  }
}

/// 單選的一列，右邊可以有金額，選中的有勾。
class PlanChoice extends StatelessWidget {
  const PlanChoice({
    super.key,
    required this.title,
    required this.detail,
    required this.selected,
    required this.onTap,
    this.value,
  });

  final String title, detail;
  final bool selected;
  final VoidCallback onTap;
  final num? value;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return MergeSemantics(
      child: Semantics(
        button: true,
        inMutuallyExclusiveGroup: true,
        selected: selected,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: ApLayout.rowPhone),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 12,
                          children: [
                            Text(
                              title,
                              style: ApType.row.copyWith(
                                color: selected ? p.accentText : p.text,
                                fontWeight: selected ? FontWeight.w700 : null,
                              ),
                            ),
                            if (value != null)
                              ApMoney(value!, style: ApType.amountRow),
                          ],
                        ),
                        Text(
                          detail,
                          style: ApType.sub.copyWith(color: p.text2),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 20,
                    child: selected
                        ? Icon(ApIcons.check, size: 20, color: p.accentText)
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 第二步：一列一列調整，數字鍵盤固定在下面。橫著拿手機時鍵盤在右邊。
class BudgetAmountStep extends StatelessWidget {
  const BudgetAmountStep({
    super.key,
    required this.plan,
    required this.selected,
    required this.onSelect,
    required this.onNext,
  });

  final BudgetPlan plan;
  final String selected;
  final ValueChanged<String> onSelect;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final row = plan.shown.firstWhere((row) => row.id == selected);
      final side = box.maxWidth > box.maxHeight && box.maxHeight < 560;
      final keyHeight = side
          ? ((box.maxHeight - 110) / 4).clamp(36.0, 52.0)
          : box.maxHeight < 600
          ? 42.0
          : 50.0;
      final list = _list(context);
      final keypad = SafeArea(
        top: false,
        left: false,
        minimum: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (row.amount.message case final message?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: PlanError(message),
              ),
            AmountKeypad(
              form: row.amount,
              keyHeight: keyHeight,
              saveLabel: trKey('uiAppPlanNext'),
              onSave: onNext,
              busy: false,
            ),
          ],
        ),
      );
      final body = side
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: list),
                SizedBox(
                  width: 360,
                  child: SingleChildScrollView(child: keypad),
                ),
              ],
            )
          : Column(
              children: [
                Expanded(child: list),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: ApLayout.form),
                  child: keypad,
                ),
              ],
            );
      return Focus(
        autofocus: true,
        onKeyEvent: (_, event) => handleAmountKey(row.amount, event),
        child: body,
      );
    },
  );

  Widget _list(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: ApLayout.form - 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ApCard.rows(rows: [_row(plan.total)]),
            if (plan.withCategories) ...[
              const SizedBox(height: 12),
              BudgetCompare(plan: plan),
              const SizedBox(height: 12),
              ApCard.rows(
                rows: [for (final row in plan.rows.skip(1)) _row(row)],
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _row(PlanRow row) => _AmountRow(
    key: ValueKey('plan-row-${row.id}'),
    row: row,
    selected: row.id == selected,
    onTap: () => onSelect(row.id),
  );
}

/// 各分類加起來和總預算差多少。
class BudgetCompare extends StatelessWidget {
  const BudgetCompare({super.key, required this.plan});

  final BudgetPlan plan;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final sum = plan.categorySum, total = plan.total.amount.value;
    final gap = total == null ? null : total - sum;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Semantics(
        liveRegion: true,
        child: Text(
          [
            trKey('uiAppPlanSumIs', {'amount': formatMoney(sum)}),
            if (gap != null && gap > 0)
              trKey('uiAppPlanSumUnder', {'amount': formatMoney(gap)})
            else if (gap != null && gap < 0)
              trKey('uiAppPlanSumOver', {'amount': formatMoney(-gap)})
            else if (gap == 0)
              trKey('uiAppPlanSumSame'),
          ].join('，'),
          style: ApType.body.copyWith(
            color: gap != null && gap < 0 ? p.warn : p.text2,
          ),
        ),
      ),
    );
  }
}

class _AmountRow extends StatefulWidget {
  const _AmountRow({
    super.key,
    required this.row,
    required this.selected,
    required this.onTap,
  });

  final PlanRow row;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_AmountRow> createState() => _AmountRowState();
}

class _AmountRowState extends State<_AmountRow> {
  @override
  void didUpdateWidget(_AmountRow old) {
    super.didUpdateWidget(old);
    if (!widget.selected || old.selected) return;
    // 換到這一列時捲到看得見的地方，鍵盤不會蓋住。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final row = widget.row;
    final category = row.category;
    final amount = row.amount;
    final name = category?.name ?? trKey('uiAppHomeCalcBudget');
    final empty = amount.amount.isEmpty;
    final past = row.past;
    final note = row.child
        ? trKey('uiAppPlanInside', {'name': row.parent!.name})
        : past.every((v) => v == 0)
        ? trKey('uiAppPlanNoSpend')
        : trKey('uiAppPlanPast', {
            'count': past.length,
            'amounts': [for (final v in past.reversed) formatMoney(v)]
                .join('／'),
          });
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: widget.selected,
        child: Material(
          color: widget.selected ? p.accentSoft : p.surface,
          child: InkWell(
            onTap: widget.onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 72),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  category == null
                      ? const ApIconBadge(icon: ApIcons.gauge)
                      : ApCategoryBadge(
                          name: name,
                          parent: row.parent?.name ?? '',
                          color: (row.parent ?? category).color,
                        ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          children: [
                            Text(name, style: ApType.row),
                            Text(
                              empty
                                  ? trKey('uiAppPlanNotSet')
                                  : amount.amount.display(0),
                              style: ApType.amountRow.copyWith(
                                fontWeight: empty ? FontWeight.w400 : null,
                                color: widget.selected
                                    ? p.accentText
                                    : empty
                                    ? p.text3
                                    : p.text,
                              ),
                            ),
                          ],
                        ),
                        Text(note, style: ApType.sub.copyWith(color: p.text2)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
