import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'plan_dates.dart';
import 'plan_form.dart';
import 'plan_models.dart';
import 'plan_widgets.dart';
import 'plan_words.dart';
import 'recurring_source.dart';

/// 平均每月固定支出多少，和接下來 7 天要付的。
class RecurringHero extends StatelessWidget {
  const RecurringHero({super.key, required this.book, required this.onAdd});

  final RecurringBook book;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final strong = TextStyle(color: p.text, fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    trKey('uiAppPlanMonthlyFixed'),
                    style: ApType.row.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              if (onAdd != null)
                ApButton.outline(
                  key: const ValueKey('plan-add'),
                  icon: ApIcons.plus,
                  label: trKey('commonAdd'),
                  onPressed: onAdd,
                ),
            ],
          ),
          ApMoney.hero(book.monthlyExpense.round()),
          const SizedBox(height: 4),
          PlanText(
            () => book.soonCount == 0
                ? trKey('uiAppPlanWeekNone')
                : trKey('uiAppPlanWeek', {
                    'count': book.soonCount,
                    'amount': planMoney(book.soonAmount),
                  }),
            style: ApType.body.merge(strong),
          ),
          if (book.monthlyIncome > 0)
            PlanText(
              () => trKey('uiAppPlanMonthlyIncome', {
                'amount': planMoney(book.monthlyIncome.round()),
              }),
              style: ApType.body.copyWith(color: p.text2),
            ),
          if (book.excluded > 0)
            Text(
              trKey('uiRecurringSumExcluded', {'count': book.excluded}),
              style: ApType.body.copyWith(color: p.text2),
            ),
        ],
      ),
    );
  }
}

class RecurringGroup extends StatelessWidget {
  const RecurringGroup({
    super.key,
    required this.title,
    required this.book,
    required this.items,
    required this.working,
    required this.onOpen,
    this.action,
    this.onFix,
    this.onResume,
  });

  final String title;

  /// 標題右邊的按鈕，沒有時寫有幾筆。
  final Widget? action;
  final RecurringBook book;
  final List<Recurring> items;
  final Set<String> working;
  final ValueChanged<Recurring> onOpen;

  /// 檢視者沒有。
  final ValueChanged<Recurring>? onFix, onResume;

  @override
  Widget build(BuildContext context) => ApCard.rows(
    header: ApCardHeader(
      title: title,
      trailing:
          action ??
          Text(
            trKey('uiAppPlanItems', {'count': items.length}),
            style: ApType.sub.copyWith(color: context.ap.text2),
          ),
    ),
    rows: [for (final item in items) _row(context, item)],
  );

  Widget _row(BuildContext context, Recurring item) {
    final p = context.ap;
    final today = book.today, next = item.next;
    final paused = !item.isActive;
    final stuck = item.needsAttention && !paused;
    final trouble = stuck || item.missed(today);
    final account = book.refs.accountName(item.accountId);
    final category = book.refs.category(item.categoryId);
    final parent = category == null ? null : book.refs.parentOf(category);
    final foreign = item.currency != 'TWD';
    final action = stuck && onFix != null
        ? (trKey('uiAppPlanFix'), () => onFix!(item))
        : paused && onResume != null
        ? (trKey('uiAppPlanResume'), () => onResume!(item))
        : null;
    final about = [
      if (paused)
        trKey('uiAppPlanPausedNote')
      else if (next != null && !trouble) ...[
        planAway(next, today),
        if (daysBetween(today, next) > 1) planSoon(next, today),
      ],
      if (account.isNotEmpty) account,
    ].join('・');
    final row = ApRow(
      key: ValueKey('recurring-${item.id}'),
      leading: ApCategoryBadge(
        name: category?.name ?? '',
        parent: parent?.name ?? '',
        color: (parent ?? category)?.color ?? '',
        kind: item.expense ? 'expense' : 'income',
      ),
      title: book.name(item),
      subtitle: about.isEmpty ? null : about,
      amount: ApMoney.flow(
        item.amount,
        item.expense ? ApFlow.expense : ApFlow.income,
        color: paused ? p.text3 : null,
      ),
      note: ValueListenableBuilder(
        valueListenable: amountsHidden,
        builder: (context, _, _) => Text(
          [
            if (foreign)
              planMoney(originalAmount(item), currency: item.currency),
            frequencyName(item.frequency),
          ].join('・'),
          textAlign: TextAlign.end,
          style: ApType.sub.copyWith(color: p.text2),
        ),
      ),
      onTap: () => onOpen(item),
    );
    if (!trouble && action == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(68, 0, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (trouble) PlanNotice(troubleText(book, item)),
              if (action != null) ...[
                if (trouble) const SizedBox(height: 8),
                ApButton.outline(
                  label: action.$1,
                  busy: working.contains(item.id),
                  onPressed: action.$2,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 為什麼停住、要做什麼、之後會怎樣。只是還沒記的，說從哪一期開始。
String troubleText(RecurringBook book, Recurring item) {
  final next = item.next;
  if (item.missed(book.today)) {
    final late = item.dueBetween(DateTime(0), book.today);
    final date = planDay(late.first, book.today);
    return late.length == 1
        ? trKey('uiRecurringMissedOne', {'date': date})
        : trKey('uiRecurringMissedMany', {'date': date, 'count': late.length});
  }
  final why = trKey(switch (book.why(item)) {
    RecurringTrouble.category => 'uiAppPlanNoCategory',
    RecurringTrouble.account => 'uiAppPlanNoAccount',
    RecurringTrouble.card => 'uiAppPlanCardOff',
    RecurringTrouble.unknown => 'uiAppPlanCannotPost',
  });
  if (next == null || next.isAfter(book.today)) return why;
  return '$why${trKey('uiAppPlanWillCatchUp', {'date': planDay(next, book.today)})}';
}

/// 常常重複出現的交易，問要不要設成固定收支。
class RecurringSuggestions extends StatelessWidget {
  const RecurringSuggestions({
    super.key,
    required this.book,
    required this.working,
    required this.onUse,
    required this.onDismiss,
  });

  final RecurringBook book;
  final Set<String> working;
  final ValueChanged<RecurringSuggestion> onUse, onDismiss;

  @override
  Widget build(BuildContext context) => ApCard.rows(
    header: ApCardHeader(title: trKey('uiAppPlanSuggested')),
    rows: [
      for (final item in book.suggestions)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(item),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(68, 0, 16, 10),
              child: Wrap(
                spacing: 4,
                children: [
                  ApButton.outline(
                    label: trKey('featuresSmartAssistCreateRecurring'),
                    onPressed: () => onUse(item),
                  ),
                  ApButton.text(
                    label: trKey('featuresSmartAssistDismiss'),
                    busy: working.contains(item.signature),
                    onPressed: () => onDismiss(item),
                  ),
                ],
              ),
            ),
          ],
        ),
    ],
  );

  Widget _row(RecurringSuggestion item) {
    final prefill = item.prefill;
    final category = book.refs.category(prefill.categoryId);
    final parent = category == null ? null : book.refs.parentOf(category);
    return ApRow(
      leading: ApCategoryBadge(
        name: category?.name ?? item.categoryName,
        parent: parent?.name ?? '',
        color: (parent ?? category)?.color ?? '',
        kind: prefill.expense ? 'expense' : 'income',
      ),
      title: prefill.note.trim().isNotEmpty
          ? prefill.note.trim()
          : category?.name ?? item.categoryName,
      subtitle: [
        trKey('uiAppPlanSeen', {'count': item.occurrences}),
        if (item.accountName.isNotEmpty) item.accountName,
      ].join('・'),
      amount: ApMoney.flow(
        item.amount,
        prefill.expense ? ApFlow.expense : ApFlow.income,
        currency: prefill.currency,
      ),
      note: Text(frequencyName(prefill.frequency), style: ApType.sub),
    );
  }
}

/// 頁尾的說明：這裡管的是記帳，不是訂閱本身。
class RecurringAbout extends StatelessWidget {
  const RecurringAbout({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Text(
      trKey('uiAppPlanOnlyRecords'),
      style: ApType.sub.copyWith(color: context.ap.text2),
    ),
  );
}
