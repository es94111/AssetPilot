import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'goal_rows.dart';
import 'goals_source.dart';
import 'loan_form.dart';
import 'loan_math.dart';
import 'plan_amount.dart';
import 'plan_dates.dart';
import 'plan_detail.dart';
import 'plan_form.dart';
import 'plan_models.dart';
import 'plan_save.dart';
import 'plan_widgets.dart';
import 'plan_words.dart';

/// 一筆貸款：剩多少、下次繳多少、每月多還會怎樣、每一期的明細。
class LoanDetail extends StatefulWidget {
  const LoanDetail({super.key, required this.source, required this.id});

  final GoalsSource source;
  final String id;

  @override
  State<LoanDetail> createState() => _LoanDetailState();
}

class _LoanDetailState extends State<LoanDetail> {
  /// 日期已經過了的期數預設收起來，先看接下來的。
  bool _past = false;

  /// 600 期的試算不用每次重畫都算。
  (num version, LoanSchedule? schedule)? _computed;

  LoanSchedule? _schedule(Loan loan) {
    if (_computed?.$1 != loan.updatedAt) {
      _computed = (
        loan.updatedAt,
        LoanSchedule.of(
          principal: loan.principal,
          annualRate: loan.rate,
          periods: loan.periods,
        ),
      );
    }
    return _computed!.$2;
  }

  @override
  Widget build(BuildContext context) => PlanDetail<Loan>(
    source: widget.source,
    find: (book) => book.loan(widget.id),
    name: (loan) => loan.name,
    form: (_, loan) => LoanFormScreen(existing: loan),
    deleteTitle: (loan) => trKey('uiAppPlanDeleteLoan', {
      'name': loan.name,
      'amount': planMoney(loan.principal),
    }),
    deleteBody: trKey('uiAppPlanDeleteLoanBody'),
    onDelete: (loan) => planDelete(loanTable, loan),
    slivers: (context, book, loan) {
      final schedule = loan.valid ? _schedule(loan) : null;
      return [
        SliverToBoxAdapter(
          child: _Head(loan: loan, today: book.today),
        ),
        SliverToBoxAdapter(
          child: _Facts(loan: loan, today: book.today),
        ),
        if (schedule != null && !loan.done && loan.periodsLeft > 1)
          SliverToBoxAdapter(
            child: _Faster(
              key: ValueKey('${loan.id}-${loan.updatedAt}'),
              loan: loan,
              today: book.today,
            ),
          ),
        if (schedule != null) ..._table(context, loan, schedule, book.today),
      ];
    },
  );

  List<Widget> _table(
    BuildContext context,
    Loan loan,
    LoanSchedule schedule,
    DateTime today,
  ) {
    final p = context.ap;
    final start = loan.startDate ?? today;
    final skip = _past || loan.done ? 0 : loan.elapsed;
    final rows = schedule.payments;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    trKey('featuresGoalsScheduleTitleFallback'),
                    style: ApType.section,
                  ),
                ),
              ),
              if (loan.elapsed > 0 && !loan.done)
                ApButton.text(
                  label: trKey(
                    _past ? 'uiAppPlanHidePast' : 'uiAppPlanShowPast',
                    {'count': loan.elapsed},
                  ),
                  onPressed: () => setState(() => _past = !_past),
                ),
            ],
          ),
        ),
      ),
      DecoratedSliver(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(ApCorner.card),
          boxShadow: Theme.of(context).brightness == Brightness.dark
              ? null
              : ApShadow.card,
          border: Theme.of(context).brightness == Brightness.dark
              ? Border.all(color: p.line)
              : null,
        ),
        // 最多 600 期，看得到的才建立。
        sliver: SliverList.separated(
          itemCount: rows.length - skip,
          separatorBuilder: (_, _) =>
              Divider(height: 1, color: p.line, indent: 16, endIndent: 16),
          itemBuilder: (_, index) {
            final row = rows[index + skip];
            return _Period(
              row: row,
              due: addMonths(start, row.period - 1),
              today: today,
              next: !loan.done && row.period == loan.elapsed + 1,
            );
          },
        ),
      ),
    ];
  }
}

class _Head extends StatelessWidget {
  const _Head({required this.loan, required this.today});

  final Loan loan;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    if (!loan.valid) return PlanNotice(trKey('uiAppPlanLoanInvalid'));
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            trKey('featuresGoalsRemainingBalance'),
            style: ApType.row.copyWith(fontWeight: FontWeight.w600),
          ),
          ApMoney.hero(loan.balance.round()),
          const SizedBox(height: 4),
          Text(
            loanLead(loan, today),
            style: ApType.row.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          PlanProgress(value: loan.elapsed / loan.periods, height: 12),
          const SizedBox(height: 6),
          Text(loanElapsed(loan), style: ApType.body.copyWith(color: p.text2)),
        ],
      ),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.loan, required this.today});

  final Loan loan;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final next = loan.nextDue;
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (loan.valid && !loan.done && next != null) ...[
            Text(
              trKey('uiAppPlanNextPayment', {
                'date': planSoon(next, today),
                'away': planAway(next, today),
              }),
              style: ApType.body.copyWith(color: context.ap.text2),
            ),
            ApMoney(
              loan.nextPayment.round(),
              symbol: true,
              style: ApType.amountMid,
              fit: true,
            ),
            const SizedBox(height: 4),
          ],
          PlanFact(
            trKey('uiAppPlanLoanAmount'),
            ApMoney(loan.principal.round()),
          ),
          PlanFact(trKey('uiAppPlanLoanRate'), Text('${loan.rate}%')),
          if (loan.valid) ...[
            PlanFact(
              trKey('featuresGoalsMonthlyPayment'),
              ApMoney(loan.monthly.round()),
            ),
            PlanFact(
              trKey('uiAppPlanLoanInterest'),
              ApMoney(loan.interest.round()),
            ),
            if (!loan.done)
              PlanFact(
                trKey('uiAppPlanLoanInterestLeft'),
                ApMoney(loan.interestLeft.round()),
              ),
            PlanFact(
              trKey('featuresGoalsTotalPayment'),
              ApMoney(loan.total.round()),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            trKey('uiAppPlanLoanNote'),
            style: ApType.sub.copyWith(color: context.ap.text2),
          ),
        ],
      ),
    );
  }
}

/// 試算每個月多還一些：早幾個月還清、少付多少利息。
class _Faster extends StatefulWidget {
  const _Faster({super.key, required this.loan, required this.today});

  final Loan loan;
  final DateTime today;

  @override
  State<_Faster> createState() => _FasterState();
}

class _FasterState extends State<_Faster> {
  static const _step = 500;
  num _extra = 1000;

  Future<void> _type() async {
    final value = await pickAmount(
      context,
      title: trKey('uiAppPlanFaster'),
      value: _extra,
      max: LoanSchedule.maxAmount,
      saveLabel: trKey('uiAppDone'),
    );
    if (value != null && mounted) setState(() => _extra = value);
  }

  String get _result {
    final loan = widget.loan;
    final gain = payFaster(
      balance: loan.balance,
      annualRate: loan.rate,
      monthly: loan.monthly,
      extra: _extra,
      periodsLeft: loan.periodsLeft,
    );
    if (gain == null || gain.months <= 0) return trKey('uiAppPlanFasterNone');
    final date = addMonths(loan.finalDue ?? widget.today, -gain.months);
    return trKey(
      gain.interest.round() > 0
          ? 'uiAppPlanFasterResult'
          : 'uiAppPlanFasterNoInterest',
      {
        'date': planMonth(date, widget.today),
        'months': gain.months,
        'interest': planMoney(gain.interest.round()),
      },
    );
  }

  @override
  Widget build(BuildContext context) => ApCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(trKey('uiAppPlanFaster'), style: ApType.section),
        const SizedBox(height: 8),
        PlanStepper(
          value: _extra,
          step: _step,
          least: _step,
          onChanged: (value) => setState(() => _extra = value),
          onType: _type,
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: PlanText(
            () => _result,
            align: TextAlign.center,
            style: ApType.row.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          trKey('uiAppPlanLoanEstimate'),
          textAlign: TextAlign.center,
          style: ApType.sub.copyWith(color: context.ap.text2),
        ),
      ],
    ),
  );
}

/// 攤還表的一期。手機放不下六欄，所以本金、利息、剩下的放第二行。
class _Period extends StatelessWidget {
  const _Period({
    required this.row,
    required this.due,
    required this.today,
    required this.next,
  });

  final LoanPayment row;
  final DateTime due, today;
  final bool next;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final sub = ApType.sub.copyWith(color: p.text2);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(
                  [
                    trKey('uiAppPlanPeriod', {'period': row.period}),
                    planDay(due, today),
                    if (next) trKey('uiAppPlanPeriodNext'),
                  ].join('・'),
                  style: next
                      ? ApType.row.copyWith(fontWeight: FontWeight.w600)
                      : ApType.row,
                ),
                ApMoney(row.payment.round(), style: ApType.amountRow),
              ],
            ),
            const SizedBox(height: 2),
            PlanText(
              () => trKey('uiAppPlanPeriodParts', {
                'principal': planMoney(row.principal.round()),
                'interest': planMoney(row.interest.round()),
                'balance': planMoney(row.balance.round()),
              }),
              style: sub,
            ),
          ],
        ),
      ),
    );
  }
}
