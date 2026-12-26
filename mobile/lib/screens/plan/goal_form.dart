import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../transactions/tx_category_picker.dart';
import '../transactions/tx_refs.dart';
import 'goals_source.dart';
import 'loan_math.dart';
import 'plan_amount.dart';
import 'plan_dates.dart';
import 'plan_form.dart';
import 'plan_models.dart';
import 'plan_save.dart';
import 'plan_widgets.dart';
import 'plan_words.dart';

enum _Link { account, category, none }

/// 新增或修改儲蓄目標。
class GoalFormScreen extends StatefulWidget {
  const GoalFormScreen({super.key, required this.refs, this.existing});

  final TxRefs refs;
  final Goal? existing;

  @override
  State<GoalFormScreen> createState() => _GoalFormScreenState();
}

class _GoalFormScreenState extends State<GoalFormScreen>
    with PlanSaving<GoalFormScreen, Goal> {
  final _name = TextEditingController();
  final _nameKey = GlobalKey(), _amountKey = GlobalKey();
  final _linkKey = GlobalKey();
  num? _amount;
  late DateTime _date;
  _Link _link = _Link.account;
  String? _accountId, _categoryId;
  bool _tried = false;
  late Map<String, dynamic> _opened;

  /// 使用者看過的那一版。選過要用哪一邊之後，換成別的裝置存的。
  late Goal? _seen = widget.existing;

  late final _create = PlanCreate<Goal>(
    list: listGoals,
    idOf: (goal) => goal.id,
    same: (goal, body) => goal.same(body),
    version: (goal) => goal.updatedAt,
  );

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    if (widget.existing case final goal?) {
      _fill(goal);
    } else {
      _date = addMonths(LedgerClock.today(), 12);
    }
    _opened = _body();
    _name.addListener(() => setState(() {}));
  }

  void _fill(Goal goal) {
    _name.text = goal.name;
    _amount = goal.target;
    _date = goal.targetDate ?? addMonths(LedgerClock.today(), 12);
    _link = goal.accountId.isNotEmpty
        ? _Link.account
        : goal.categoryId.isNotEmpty
        ? _Link.category
        : _Link.none;
    _accountId = widget.refs.account(goal.accountId)?.id;
    _categoryId = widget.refs.category(goal.categoryId)?.id;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Map<String, dynamic> _body() => {
    'name': _name.text.trim(),
    'targetAmount': _amount?.round(),
    'targetDate': dayText(_date),
    'accountId': _link == _Link.account ? _accountId : null,
    'categoryId': _link == _Link.category ? _categoryId : null,
  };

  bool _dirty() => _body().toString() != _opened.toString();

  String? get _linkError => switch (_link) {
    _Link.account when _accountId == null => trKey(
      'mobileLegacySelectAnAccount',
    ),
    _Link.category when _categoryId == null => trKey(
      'mobileLegacySelectACategory',
    ),
    _ => null,
  };

  Future<void> _save() async {
    final wrong = [
      if (_name.text.trim().isEmpty) _nameKey,
      if (_amount == null) _amountKey,
      if (_linkError != null) _linkKey,
    ];
    if (wrong.isNotEmpty) {
      setState(() => _tried = true);
      return reveal(wrong.first);
    }
    final body = _body();
    final id = widget.existing?.id;
    await submit(
      () => id == null
          ? _create.run(
              body,
              post: () => ledger.api.createGoal({...body, ..._create.extra}),
              put: (id) =>
                  ledger.api.updateGoal(id, {...body, ..._create.extra}),
            )
          : planUpdate(
              goalTable,
              _seen!,
              body,
              onConflict: (latest) => theirs = _seen = latest,
            ),
      done: () => trKey(id == null ? 'uiAppPlanAdded' : 'uiAppPlanUpdated', {
        'name': body['name'],
      }),
    );
  }

  String _linkText(String accountId, String categoryId) {
    final account = widget.refs.accountName(accountId);
    if (account.isNotEmpty) return account;
    final category = widget.refs.categoryPath(categoryId);
    return category.isNotEmpty ? category : trKey('featuresGoalsLinkNone');
  }

  List<PlanDifference> _differences(Goal latest) {
    final today = LedgerClock.today();
    final body = _body();
    final date = latest.targetDate;
    return [
      (
        label: trKey('uiAppPlanGoalName'),
        theirs: latest.name,
        mine: _name.text,
      ),
      (
        label: trKey('uiAppPlanGoalAmount'),
        theirs: planMoney(latest.target),
        mine: _amount == null ? '—' : planMoney(_amount!),
      ),
      (
        label: trKey('featuresGoalsTargetDateLabel'),
        theirs: date == null ? '—' : planDay(date, today),
        mine: planDay(_date, today),
      ),
      (
        label: trKey('uiAppPlanLink'),
        theirs: _linkText(latest.accountId, latest.categoryId),
        mine: _linkText(
          '${body['accountId'] ?? ''}',
          '${body['categoryId'] ?? ''}',
        ),
      ),
    ].where((row) => row.theirs != row.mine).toList();
  }

  Future<void> _pickAmount() async {
    final value = await pickAmount(
      context,
      title: trKey('uiAppPlanGoalAmount'),
      value: _amount,
      max: LoanSchedule.maxAmount,
      saveLabel: trKey('uiAppDone'),
    );
    if (value != null && mounted) setState(() => _amount = value);
  }

  Future<void> _pickDate() async {
    final today = LedgerClock.today();
    final first = DateTime(today.year, today.month, today.day + 1);
    final day = await apPickDate(
      context,
      initial: _date.isBefore(first) ? first : _date,
      first: first,
      today: today,
      shortcuts: false,
    );
    if (day != null && mounted) setState(() => _date = day);
  }

  Future<void> _pickSource() async {
    if (_link == _Link.category) {
      final picked = await txPickCategory(
        context,
        refs: widget.refs,
        kinds: const ['expense'],
        value: _categoryId ?? '',
        parents: true,
      );
      if (picked != null && mounted) setState(() => _categoryId = picked.id);
      return;
    }
    final picked = await apPickOption<String>(
      context,
      title: trKey('featuresCommonAccount'),
      value: _accountId,
      options: [
        for (final a in widget.refs.accounts)
          ApOption(
            a.id,
            a.name,
            detail: planMoney(a.balance, currency: a.currency),
          ),
      ],
    );
    if (picked != null && mounted) setState(() => _accountId = picked.value);
  }

  /// 照現在填的，每個月大約要存多少。不知道已經存多少時不猜。
  String? get _hint {
    final amount = _amount;
    if (amount == null) return null;
    final account = widget.refs.account(_accountId ?? '');
    final num saved;
    if (_link == _Link.account) {
      if (account == null || account.currency != 'TWD') return null;
      saved = account.balance < 0 ? 0 : account.balance;
    } else {
      if (!_isNew) return null;
      saved = 0;
    }
    final days = daysBetween(LedgerClock.today(), _date);
    if (days <= 0) return null;
    if (saved >= amount) return trKey('uiAppPlanAlready');
    return trKey('uiAppPlanNeedMonthly', {
      'left': planMoney((amount - saved).round()),
      'amount': planMoney(monthlyNeeded(amount - saved, days)),
    });
  }

  @override
  Widget build(BuildContext context) {
    final today = LedgerClock.today();
    final hint = _hint;
    return PlanForm(
      ledgerId: ledger.id,
      title: trKey(_isNew ? 'featuresGoalsNewGoal' : 'featuresGoalsEditGoal'),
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
          label: trKey('uiAppPlanGoalName'),
          hint: trKey('uiAppPlanGoalNameHint'),
          controller: _name,
          textInputAction: TextInputAction.done,
          inputFormatters: [LengthLimitingTextInputFormatter(60)],
          error: _tried && _name.text.trim().isEmpty
              ? trKey('uiAppPlanNeedName')
              : null,
        ),
        PlanPick(
          key: _amountKey,
          label: trKey('uiAppPlanGoalAmount'),
          value: _amount == null ? null : formatMoney(_amount!),
          strong: true,
          icon: ApIcons.calculator,
          onTap: _pickAmount,
          error: _tried && _amount == null ? trKey('uiAddNeedAmount') : null,
        ),
        PlanPick(
          label: trKey('featuresGoalsTargetDateLabel'),
          value: '${planDay(_date, today)}（${planAway(_date, today)}）',
          icon: ApIcons.calendar,
          onTap: _pickDate,
        ),
        ApFieldFrame(
          label: trKey('uiAppPlanLinkHow'),
          helper: trKey(switch (_link) {
            _Link.account => 'uiAppPlanLinkAccountHint',
            _Link.category => 'uiAppPlanLinkCategoryHint',
            _Link.none => 'uiAppPlanLinkNoneHint',
          }),
          child: ApSegmented<_Link>(
            options: [
              (_Link.account, trKey('uiAppPlanLinkAccount')),
              (_Link.category, trKey('uiAppPlanLinkCategory')),
              (_Link.none, trKey('featuresGoalsLinkNone')),
            ],
            value: _link,
            onChanged: (value) => setState(() => _link = value),
          ),
        ),
        if (_link != _Link.none)
          PlanPick(
            key: _linkKey,
            label: trKey(
              _link == _Link.account
                  ? 'featuresCommonAccount'
                  : 'dashboardTableCategory',
            ),
            value: _link == _Link.account
                ? widget.refs.account(_accountId ?? '')?.name
                : _categoryId == null
                ? null
                : widget.refs.categoryPath(_categoryId!),
            onTap: _pickSource,
            error: _tried ? _linkError : null,
          ),
        if (hint != null) ApCard(child: Text(hint, style: ApType.row)),
      ],
    );
  }
}
