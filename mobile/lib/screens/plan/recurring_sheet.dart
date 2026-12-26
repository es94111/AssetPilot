import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'plan_dates.dart';
import 'plan_form.dart';
import 'plan_widgets.dart';
import 'plan_words.dart';
import 'recurring_rows.dart';
import 'recurring_source.dart';

enum RecurringAction { catchUp, edit, toggle, delete }

/// 一筆固定收支的內容、接下來三次的日期，以及可以做的事。
Future<RecurringAction?> showRecurring(
  BuildContext context, {
  required RecurringBook book,
  required Recurring item,
  required bool readOnly,
  required bool catchingUp,
}) => apShowSheet<RecurringAction>(
  context,
  title: book.name(item),
  builder: (context) => _Detail(
    book: book,
    item: item,
    readOnly: readOnly,
    catchingUp: catchingUp,
  ),
);

class _Detail extends StatelessWidget {
  const _Detail({
    required this.book,
    required this.item,
    required this.readOnly,
    required this.catchingUp,
  });

  final RecurringBook book;
  final Recurring item;
  final bool readOnly, catchingUp;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final today = book.today;
    final foreign = item.currency != 'TWD';
    final account = book.refs.accountName(item.accountId);
    final category = book.refs.categoryPath(item.categoryId);
    final start = item.start, last = parseDay(item.lastGenerated);
    final stuck = item.isActive && item.needsAttention;
    final missed = item.missed(today);
    void done(RecurringAction action) => Navigator.pop(context, action);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApMoney(
            originalAmount(item),
            currency: item.currency,
            symbol: true,
            style: ApType.amountLarge,
            color: item.expense ? p.text : p.income,
            fit: true,
          ),
          Text(
            [
              frequencyName(item.frequency),
              if (!item.isActive) trKey('uiAppPlanPausedNote'),
            ].join('・'),
            style: ApType.body.copyWith(color: p.text2),
          ),
          if (stuck || missed) ...[
            const SizedBox(height: 8),
            PlanNotice(troubleText(book, item)),
          ],
          const SizedBox(height: 8),
          if (item.isActive && !stuck && !missed && start != null)
            PlanFact(
              trKey('uiAppPlanNextThree'),
              Text(
                [
                  for (final day in nextRuns(start, item.frequency, last: last))
                    (item.frequency == 'yearly' ? planDay : planSoon)(
                      day,
                      today,
                    ),
                ].join('、'),
              ),
            ),
          if (foreign) PlanFact(trKey('uiAppPlanInTwd'), ApMoney(item.amount)),
          if (item.fxFee > 0)
            PlanFact(trKey('uiAppPlanCardFee'), ApMoney(item.fxFee.round())),
          PlanFact(
            trKey('dashboardTableCategory'),
            Text(category.isEmpty ? trKey('uiAppPlanMissing') : category),
          ),
          PlanFact(
            trKey('featuresCommonAccount'),
            Text(account.isEmpty ? trKey('uiAppPlanMissing') : account),
          ),
          if (start != null)
            PlanFact(
              trKey('featuresRecurringStartDate'),
              Text(planDay(start, today)),
            ),
          if (last != null)
            PlanFact(trKey('uiAppPlanLastPosted'), Text(planDay(last, today))),
          if (item.excludeFromStats)
            PlanFact(
              trKey('uiAppPlanStats'),
              Text(trKey('featuresCommonExcludeFromStats')),
            ),
          const SizedBox(height: 12),
          if (!readOnly) ...[
            if (missed) ...[
              ApButton(
                label: trKey('uiRecurringCatchUp'),
                large: true,
                busy: catchingUp,
                onPressed: () => done(RecurringAction.catchUp),
              ),
              const SizedBox(height: 8),
              ApButton.outline(
                label: trKey('commonEdit'),
                onPressed: () => done(RecurringAction.edit),
              ),
            ] else
              ApButton(
                label: trKey(stuck ? 'uiAppPlanFix' : 'commonEdit'),
                large: true,
                onPressed: () => done(RecurringAction.edit),
              ),
            const SizedBox(height: 8),
            ApButton.outline(
              label: trKey(
                item.isActive ? 'uiAppPlanPause' : 'uiAppPlanResume',
              ),
              onPressed: () => done(RecurringAction.toggle),
            ),
            const SizedBox(height: 8),
            ApButton.danger(
              label: trKey('commonDelete'),
              onPressed: () => done(RecurringAction.delete),
            ),
            const SizedBox(height: 8),
          ],
          if (item.expense) const RecurringAbout(),
        ],
      ),
    );
  }
}
