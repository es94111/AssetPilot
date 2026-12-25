import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'budget_math.dart';
import 'budget_source.dart';
import 'plan_widgets.dart';

String budgetName(BudgetLine line) =>
    line.category?.name ?? trKey('uiAppPlanUnknownCategory');

/// 右邊那句話：還剩多少，或超出多少。
String budgetLeft(BudgetLine line, {required bool current}) {
  final left = line.budget.left;
  return left < 0
      ? trKey('uiAppPlanOverBy', {'amount': planMoney(-left)})
      : trKey(current ? 'uiAppPlanLeft' : 'uiAppPlanLeftPast', {
          'amount': planMoney(left),
        });
}

/// 進度的說明：會不會超出，或固定支出付了幾筆。用詞和網頁相同。
String budgetPace(BudgetLine line) {
  final used = trKey('uiAppPlanUsed', {'percent': line.percent});
  return switch (line.pace) {
    BudgetPace.fast => trKey('uiAppPlanAhead', {
      'amount': planMoney(line.excess),
    }),
    BudgetPace.short => trKey('uiAppPlanShort', {
      'amount': planMoney(line.lacking),
    }),
    BudgetPace.done => trKey('uiAppPlanUsedUp'),
    BudgetPace.fixed when line.due > 0 => trKey(
      line.paid > 0 ? 'uiAppPlanFixedDue' : 'uiAppPlanFixedNone',
      {'paid': line.paid, 'due': line.due},
    ),
    BudgetPace.fixed when line.paid > 0 => trKey('uiAppPlanFixedPaid', {
      'paid': line.paid,
    }),
    BudgetPace.steady when line.steady && line.percent > 0 => trKey(
      'uiAppPlanEnough',
    ),
    _ => used,
  };
}

/// 已花的長條。超出與花得快用琥珀色，一定配文字；固定支出用一般顏色。
class BudgetLineBar extends StatelessWidget {
  const BudgetLineBar(this.line, {super.key});

  final BudgetLine line;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final over = line.pace == BudgetPace.over;
    final amount = line.budget.amount;
    return ApProgress(
      value: line.spent,
      kept: amount > 0 ? line.dueAmount / amount : 0,
      // 固定支出不比進度，超出時長條代表實際花費，都不標今天。
      today: over || line.pace == BudgetPace.fixed ? null : line.today,
      height: 8,
      color: line.warn ? p.warn : p.text,
      semanticsLabel: budgetName(line),
    );
  }
}

/// 一個分類的預算。整列可以按，超出時下面直接有「調整預算」。
class BudgetRow extends StatelessWidget {
  const BudgetRow({
    super.key,
    required this.line,
    required this.current,
    required this.onTap,
    this.onAdjust,
  });

  final BudgetLine line;
  final bool current;
  final VoidCallback onTap;

  /// 檢視者與過去的月份沒有。
  final VoidCallback? onAdjust;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: amountsHidden,
    builder: (context, _, _) {
      final p = context.ap;
      final over = line.pace == BudgetPace.over;
      final pace = budgetPace(line);
      final sub = ApType.sub.copyWith(color: p.text3);
      final budget = line.budget;
      final spent = trKey('uiAppPlanSpentOf', {
        'used': planMoney(budget.used),
        'amount': planMoney(budget.amount),
      });
      final row = Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          line.nested ? 32 : 16,
          12,
          16,
          over && onAdjust != null ? 0 : 12,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ApCategoryBadge(
              name: budgetName(line),
              parent: line.parent?.name ?? '',
              color: line.parent?.color ?? line.category?.color ?? '',
              small: line.nested,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 名稱很長或字很大時，剩多少換到下一行，兩個都看得到完整的。
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      Text.rich(
                        TextSpan(
                          text: budgetName(line),
                          children: [
                            if (line.nested)
                              TextSpan(
                                text:
                                    '\u2002${trKey('uiAppPlanInside', {'name': line.parent?.name ?? ''})}',
                                style: ApType.sub.copyWith(color: p.text2),
                              ),
                          ],
                        ),
                        style: ApType.row,
                      ),
                      Text(
                        budgetLeft(line, current: current),
                        style: ApType.row.copyWith(
                          fontWeight: FontWeight.w600,
                          color: over ? p.warn : p.text,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  BudgetLineBar(line),
                  const SizedBox(height: 2),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    children: [
                      Text(spent, style: sub),
                      Text(
                        over
                            ? trKey('uiAppPlanUsed', {'percent': line.percent})
                            : pace,
                        style: line.warn
                            ? sub.copyWith(
                                color: p.warn,
                                fontWeight: FontWeight.w600,
                              )
                            : sub,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Semantics(
              button: true,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 72),
                    child: row,
                  ),
                ),
              ),
            ),
          ),
          if (over && onAdjust != null)
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: line.nested ? 64 : 56,
                bottom: 4,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  label: '${budgetName(line)}，${trKey('uiAppPlanAdjust')}',
                  child: ApButton.text(
                    label: trKey('uiAppPlanAdjust'),
                    onPressed: onAdjust,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// 固定支出自成一段，前面有小標題。
class BudgetFixedGroup extends StatelessWidget {
  const BudgetFixedGroup({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Semantics(
          header: true,
          child: Text(
            trKey('uiAppPlanFixedGroup'),
            style: ApType.sub.copyWith(
              color: context.ap.text2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

/// 沒有設預算的分類花了多少。先列五個，其他的按下才展開。
class UnbudgetedCard extends StatefulWidget {
  const UnbudgetedCard({
    super.key,
    required this.data,
    required this.onSet,
    required this.onOpen,
  });

  final BudgetMonth data;

  /// 檢視者是 null。
  final void Function(UnbudgetedSpend item)? onSet;
  final void Function(UnbudgetedSpend item) onOpen;

  @override
  State<UnbudgetedCard> createState() => _UnbudgetedCardState();
}

class _UnbudgetedCardState extends State<UnbudgetedCard> {
  static const _first = 5;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final items = widget.data.others;
    // 只多一個時直接列出來，不用多按一下。
    final short = !_all && items.length > _first + 1;
    final rest = items.skip(_first).fold<num>(0, (sum, i) => sum + i.amount);
    return ApCard.rows(
      header: ApCardHeader(
        title: trKey('uiAppPlanOthers'),
        trailing: PlanText(
          () => trKey('uiAppHomeTotal', {
            'amount': planMoney(items.fold<num>(0, (s, i) => s + i.amount)),
          }),
          style: ApType.sub.copyWith(color: p.text2),
        ),
      ),
      rows: [
        for (final item in short ? items.take(_first) : items)
          _OtherRow(
            item: item,
            onOpen: () => widget.onOpen(item),
            onSet: widget.onSet == null || item.id.isEmpty
                ? null
                : () => widget.onSet!(item),
          ),
        if (short)
          ApRow(
            leading: const ApIconBadge(icon: ApIcons.ellipsis),
            title: trKey('uiAppPlanOthersMore', {
              'count': items.length - _first,
            }),
            amount: ApMoney(rest),
            onTap: () => setState(() => _all = true),
          ),
      ],
    );
  }
}

class _OtherRow extends StatelessWidget {
  const _OtherRow({
    required this.item,
    required this.onOpen,
    required this.onSet,
  });

  final UnbudgetedSpend item;
  final VoidCallback onOpen;
  final VoidCallback? onSet;

  @override
  Widget build(BuildContext context) {
    final name = item.name.isEmpty
        ? trKey('dashboardUncategorized')
        : item.name;
    final row = ApRow(
      leading: ApCategoryBadge(name: name, color: item.color),
      title: name,
      subtitle: item.partial ? trKey('uiAppPlanOthersPartial') : null,
      amount: ApMoney(item.amount),
      onTap: onOpen,
      padding: EdgeInsets.only(left: 16, right: onSet == null ? 16 : 4),
    );
    if (onSet == null) return row;
    return Row(
      children: [
        Expanded(child: row),
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: ApIconButton(
            icon: ApIcons.circlePlus,
            label: trKey('uiAppPlanSetFor', {'name': name}),
            color: context.ap.accentText,
            onPressed: onSet,
          ),
        ),
      ],
    );
  }
}
