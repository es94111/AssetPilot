import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../home/headline.dart';
import 'budget_math.dart';
import 'budget_source.dart';
import 'plan_dates.dart';
import 'plan_widgets.dart';

/// 最上面的大數字。規則和首頁同一個函式，兩頁不會寫出不同的「還能花」。
class BudgetHero extends StatelessWidget {
  const BudgetHero({
    super.key,
    required this.source,
    required this.data,
    required this.readOnly,
    required this.onSetTotal,
  });

  final BudgetSource source;

  /// 還沒讀到時是 null，只有月份可以換。
  final BudgetMonth? data;
  final bool readOnly;
  final VoidCallback onSetTotal;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: amountsHidden,
    builder: (context, hidden, _) {
      final p = context.ap;
      final data = this.data;
      final headline = data == null
          ? null
          : homeHeadline(data.home, hidden: hidden, readOnly: readOnly);
      // 過去的月份已經結束，和分類的「調整預算」一樣不顯示。
      final adjust =
          data != null && data.total != null && data.home.current && !readOnly;
      return Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 看的是哪一個月，和網頁一樣寫在標題的位置。
            Row(
              children: [
                Flexible(
                  child: Semantics(
                    header: true,
                    liveRegion: true,
                    child: Text(
                      trKey('uiAppPlanMonthYear', {
                        'year': source.month.year,
                        'month': source.month.month,
                      }),
                      style: ApType.section,
                    ),
                  ),
                ),
                ApIconButton(
                  icon: ApIcons.chevronLeft,
                  label: trKey('dashboardFiltersPreviousMonth'),
                  onPressed: () => source.shiftMonth(-1),
                ),
                ApIconButton(
                  icon: ApIcons.chevronRight,
                  label: trKey('dashboardFiltersNextMonth'),
                  onPressed: source.isCurrent
                      ? null
                      : () => source.shiftMonth(1),
                ),
              ],
            ),
            if (headline != null)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: ApLayout.touch),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    Text(
                      headline.label,
                      style: ApType.row.copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (adjust)
                      ApButton.outline(
                        key: const ValueKey('budget-adjust'),
                        label: trKey('uiAppPlanAdjust'),
                        onPressed: onSetTotal,
                      ),
                  ],
                ),
              ),
            if (headline != null) ...[
              ApMoney.hero(
                headline.value,
                key: ValueKey(headline.label),
                live: true,
              ),
              const SizedBox(height: 4),
              if (headline.link == HomeNoteLink.budget)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Transform.translate(
                    offset: const Offset(-12, 0),
                    child: ApLink(
                      label: trKey('uiAppPlanSetTotal'),
                      onTap: onSetTotal,
                    ),
                  ),
                )
              else
                Text.rich(
                  TextSpan(
                    children: headline.link == HomeNoteLink.categories
                        ? [TextSpan(text: trKey('uiAppPlanOverHint'))]
                        : [
                            for (final (:text, :strong) in headline.note)
                              TextSpan(
                                text: text,
                                style: strong
                                    ? TextStyle(
                                        color: p.text,
                                        fontWeight: FontWeight.w600,
                                      )
                                    : null,
                              ),
                          ],
                  ),
                  style: ApType.body.copyWith(color: p.text2),
                ),
              if (data!.total != null) ...[
                const SizedBox(height: 12),
                BudgetBar(
                  label: trKey('uiBudgetTotalName'),
                  whole: true,
                  used: data.home.expense,
                  amount: data.home.budget?.total ?? data.total!.amount,
                  kept: data.home.current
                      ? data.home.budget?.fixedLeft ?? 0
                      : 0,
                  today: data.home.current
                      ? data.home.today.day / daysInMonth(data.month)
                      : null,
                ),
              ],
            ],
          ],
        ),
      );
    },
  );
}

/// 一條大長條：已花、固定支出先留、今天在哪裡，下面把數字寫出來。
class BudgetBar extends StatelessWidget {
  const BudgetBar({
    super.key,
    required this.label,
    required this.used,
    required this.amount,
    this.kept = 0,
    this.today,
    this.whole = false,
  });

  /// 是總預算，不是各分類加起來的。
  final bool whole;
  final String label;
  final num used, amount, kept;
  final double? today;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final over = used > amount;
    // 超出時整條是實際花費，「今天」的位置就不是同一個比例了。
    final at = over ? null : today;
    final style = ApType.sub.copyWith(color: p.text2);
    Widget part(String key, num value) =>
        PlanText(() => trKey(key, {'amount': planMoney(value)}), style: style);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApProgress(
          value: amount > 0 ? used / amount : 0,
          kept: amount > 0 ? kept / amount : 0,
          today: at,
          height: 12,
          color: over || used + kept > amount ? p.warn : p.text,
          semanticsLabel: label,
        ),
        if (at != null)
          ExcludeSemantics(
            child: SizedBox(
              height: MediaQuery.textScalerOf(context).scale(18),
              child: CustomSingleChildLayout(
                delegate: _Under(at),
                child: Text(trKey('featuresCalendarToday'), style: style),
              ),
            ),
          ),
        const SizedBox(height: 2),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          runSpacing: 2,
          children: [
            part('uiAppPlanSpent', used),
            if (kept > 0) part('uiAppPlanKept', kept),
            part(whole ? 'uiAppPlanTotalOf' : 'uiAppPlanBudgetOf', amount),
          ],
        ),
      ],
    );
  }
}

/// 把文字放在長條的某個位置正下方，靠邊時不超出去。
class _Under extends SingleChildLayoutDelegate {
  const _Under(this.at);

  final double at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (size.width * at - child.width / 2).clamp(0, size.width - child.width),
    0,
  );

  @override
  bool shouldRelayout(_Under old) => old.at != at;
}

/// 沒有總預算時，把各分類加起來。父分類和子分類都有設的只算父分類。
class BudgetSumCard extends StatelessWidget {
  const BudgetSumCard({super.key, required this.data});

  final BudgetMonth data;

  @override
  Widget build(BuildContext context) {
    final sum = budgetTotals(data.budgets, data.categories);
    final home = data.home;
    final left = sum.amount - sum.used;
    final style = ApType.section.copyWith(
      color: left < 0 ? context.ap.warn : null,
    );
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(trKey('uiAppPlanSum'), style: ApType.section),
              PlanText(
                () => left < 0
                    ? trKey('uiAppPlanOverBy', {'amount': planMoney(-left)})
                    : trKey(
                        home.current ? 'uiAppPlanLeft' : 'uiAppPlanLeftPast',
                        {'amount': planMoney(left)},
                      ),
                style: style,
              ),
            ],
          ),
          const SizedBox(height: 8),
          BudgetBar(
            label: trKey('uiAppPlanSum'),
            used: sum.used,
            amount: sum.amount,
            kept: data.lines
                .where((line) => !line.nested)
                .fold<num>(0, (total, line) => total + line.dueAmount),
            today: home.current
                ? home.today.day / daysInMonth(data.month)
                : null,
          ),
        ],
      ),
    );
  }
}
