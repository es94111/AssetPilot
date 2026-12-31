import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import 'goals_source.dart';
import 'loan_math.dart';
import 'plan_amount.dart';
import 'plan_dates.dart';
import 'plan_form.dart';
import 'plan_models.dart';
import 'plan_save.dart';
import 'plan_widgets.dart';
import 'plan_words.dart';

/// 新增或修改貸款。填的時候下面就看得到每月應繳與利息。
class LoanFormScreen extends StatefulWidget {
  const LoanFormScreen({super.key, this.existing});

  final Loan? existing;

  @override
  State<LoanFormScreen> createState() => _LoanFormScreenState();
}

class _LoanFormScreenState extends State<LoanFormScreen>
    with PlanSaving<LoanFormScreen, Loan> {
  final _name = TextEditingController(), _rate = TextEditingController();
  final _periods = TextEditingController();
  final _nameKey = GlobalKey(), _amountKey = GlobalKey();
  final _rateKey = GlobalKey(), _periodsKey = GlobalKey();
  num? _amount;
  late DateTime _start;

  /// App 沒有這個欄位，但修改時要原樣送回去，不能弄丟。
  String _accountId = '';
  bool _tried = false;
  late Map<String, dynamic> _opened;

  /// 使用者看過的那一版。選過要用哪一邊之後，換成別的裝置存的。
  late Loan? _seen = widget.existing;

  late final _create = PlanCreate<Loan>(
    list: listLoans,
    idOf: (loan) => loan.id,
    same: (loan, body) => loan.same(body),
    version: (loan) => loan.updatedAt,
  );

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    if (widget.existing case final loan?) {
      _fill(loan);
    } else {
      _start = LedgerClock.today();
    }
    _opened = _body();
    for (final field in [_name, _rate, _periods]) {
      field.addListener(() => setState(() {}));
    }
  }

  void _fill(Loan loan) {
    _name.text = loan.name;
    _amount = loan.principal;
    _rate.text = '${loan.rate}'.replaceFirst(RegExp(r'\.0$'), '');
    _periods.text = '${loan.periods}';
    _start = loan.startDate ?? LedgerClock.today();
    _accountId = loan.accountId;
  }

  @override
  void dispose() {
    _name.dispose();
    _rate.dispose();
    _periods.dispose();
    super.dispose();
  }

  num? get _rateValue {
    final text = _rate.text.trim();
    // 沒填和 0% 不一樣：漏填時利息會算成 0。
    final value = num.tryParse(text);
    return value == null || value < 0 || value > 100 ? null : value;
  }

  int? get _periodsValue {
    final value = int.tryParse(_periods.text.trim());
    return value == null || value < 1 || value > LoanSchedule.maxPeriods
        ? null
        : value;
  }

  LoanSchedule? get _schedule {
    final (amount, rate, periods) = (_amount, _rateValue, _periodsValue);
    if (amount == null || rate == null || periods == null) return null;
    return LoanSchedule.of(
      principal: amount,
      annualRate: rate,
      periods: periods,
    );
  }

  bool get _filled =>
      _amount != null && _rateValue != null && _periodsValue != null;

  Map<String, dynamic> _body() => {
    'name': _name.text.trim(),
    'principal': _amount?.round(),
    'annualRatePercent': _rateValue,
    'periods': _periodsValue,
    'startDate': dayText(_start),
    'accountId': _accountId.isEmpty ? null : _accountId,
  };

  bool _dirty() => _body().toString() != _opened.toString();

  Future<void> _save() async {
    final wrong = [
      if (_name.text.trim().isEmpty) _nameKey,
      if (_amount == null) _amountKey,
      if (_rateValue == null) _rateKey,
      if (_periodsValue == null) _periodsKey,
    ];
    if (wrong.isNotEmpty) {
      setState(() => _tried = true);
      return reveal(wrong.first);
    }
    if (_schedule == null) {
      return setState(() => error = trKey('uiAppPlanLoanImpossible'));
    }
    final body = _body();
    final id = widget.existing?.id;
    await submit(
      () => id == null
          ? _create.run(
              body,
              post: () =>
                  ledger.api.createRepaymentPlan({...body, ..._create.extra}),
              put: (id) => ledger.api.updateRepaymentPlan(id, {
                ...body,
                ..._create.extra,
              }),
            )
          : planUpdate(
              loanTable,
              _seen!,
              body,
              onConflict: (latest) => theirs = _seen = latest,
            ),
      done: () => trKey(id == null ? 'uiAppPlanAdded' : 'uiAppPlanUpdated', {
        'name': body['name'],
      }),
    );
  }

  List<PlanDifference> _differences(Loan latest) {
    final today = LedgerClock.today();
    final start = latest.startDate;
    return [
      (
        label: trKey('uiAppPlanLoanName'),
        theirs: latest.name,
        mine: _name.text,
      ),
      (
        label: trKey('uiGoalsPlanPrincipalField'),
        theirs: planMoney(latest.principal),
        mine: _amount == null ? '—' : planMoney(_amount!),
      ),
      (
        label: trKey('featuresGoalsRateLabel'),
        theirs: '${latest.rate}',
        mine: '${_rateValue ?? '—'}',
      ),
      (
        label: trKey('uiGoalsPlanCount'),
        theirs: '${latest.periods}',
        mine: '${_periodsValue ?? '—'}',
      ),
      (
        label: trKey('uiAppPlanLoanStart'),
        theirs: start == null ? '—' : planDay(start, today),
        mine: planDay(_start, today),
      ),
    ].where((row) => row.theirs != row.mine).toList();
  }

  Future<void> _pickAmount() async {
    final value = await pickAmount(
      context,
      title: trKey('uiGoalsPlanPrincipalField'),
      value: _amount,
      max: LoanSchedule.maxAmount,
      saveLabel: trKey('uiAppDone'),
    );
    if (value != null && mounted) setState(() => _amount = value);
  }

  Future<void> _pickStart() async {
    final day = await apPickDate(
      context,
      initial: _start,
      today: LedgerClock.today(),
    );
    if (day != null && mounted) setState(() => _start = day);
  }

  String? get _years {
    final periods = _periodsValue;
    if (periods == null || periods < 12) return null;
    final years = periods ~/ 12, months = periods % 12;
    return months == 0
        ? trKey('uiAppPlanYears', {'years': years})
        : trKey('uiAppPlanYearsMonths', {'years': years, 'months': months});
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final today = LedgerClock.today();
    final schedule = _schedule;
    return PlanForm(
      ledgerId: ledger.id,
      title: trKey(_isNew ? 'uiAppPlanAddLoan' : 'uiAppPlanEditLoan'),
      saveLabel: saveLabel(_isNew),
      onSave: _save,
      busy: busy,
      dirty: _dirty,
      error: error,
      children: [
        if (theirs case final latest?)
          PlanConflict(
            differences: _differences(latest),
            onTheirs: () => setState(() {
              _fill(latest);
              _opened = _body();
              theirs = null;
              error = null;
            }),
          ),
        ApField(
          key: _nameKey,
          label: trKey('uiAppPlanLoanName'),
          hint: trKey('uiAppPlanLoanNameHint'),
          controller: _name,
          textInputAction: TextInputAction.next,
          inputFormatters: [LengthLimitingTextInputFormatter(60)],
          error: _tried && _name.text.trim().isEmpty
              ? trKey('uiAppPlanNeedName')
              : null,
        ),
        PlanPick(
          key: _amountKey,
          label: trKey('uiGoalsPlanPrincipalField'),
          value: _amount == null ? null : formatMoney(_amount!),
          strong: true,
          icon: ApIcons.calculator,
          onTap: _pickAmount,
          error: _tried && _amount == null ? trKey('uiAddNeedAmount') : null,
        ),
        PlanPair(
          ApField(
            key: _rateKey,
            label: trKey('featuresGoalsRateLabel'),
            hint: '0',
            controller: _rate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            // 伺服器只存到小數四位。
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'^\d{0,3}(\.\d{0,4})?'),
              ),
            ],
            error: _tried && _rateValue == null
                ? trKey('uiAppPlanNeedRate')
                : null,
          ),
          ApField(
            key: _periodsKey,
            label: trKey('uiGoalsPlanCount'),
            controller: _periods,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            helper: _years,
            error: _tried && _periodsValue == null
                ? trKey('uiAppPlanNeedPeriods')
                : null,
          ),
        ),
        PlanPick(
          label: trKey('uiAppPlanLoanStart'),
          value: planDay(_start, today),
          icon: ApIcons.calendar,
          onTap: _pickStart,
          helper: trKey('uiAppPlanLoanStartHint'),
        ),
        if (_filled)
          ApCard(
            child: schedule == null
                ? PlanNotice(trKey('uiAppPlanLoanImpossible'))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        trKey('featuresGoalsMonthlyPayment'),
                        style: ApType.body.copyWith(color: p.text2),
                      ),
                      ApMoney(
                        schedule.monthly.round(),
                        symbol: true,
                        style: ApType.amountMid,
                        fit: true,
                      ),
                      const SizedBox(height: 4),
                      PlanFact(
                        trKey('uiAppPlanLoanInterest'),
                        ApMoney(schedule.interest.round()),
                      ),
                      PlanFact(
                        trKey('featuresGoalsTotalPayment'),
                        ApMoney(schedule.total.round()),
                      ),
                      PlanFact(
                        trKey('featuresGoalsFinalDue'),
                        Text(
                          planMonth(
                            addMonths(_start, _periodsValue! - 1),
                            today,
                          ),
                        ),
                      ),
                      Text(
                        trKey('uiAppPlanLoanEstimate'),
                        style: ApType.sub.copyWith(color: p.text2),
                      ),
                    ],
                  ),
          ),
      ],
    );
  }
}
