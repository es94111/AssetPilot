import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart' show OtherLedgerNote;
import 'budget_check.dart';
import 'budget_history.dart';
import 'budget_math.dart';
import 'budget_plan.dart';
import 'budget_save.dart';
import 'budget_setup_steps.dart';
import 'budget_source.dart';
import 'plan_form.dart';
import 'plan_save.dart';
import 'plan_widgets.dart';

/// 設定一個月的預算，三步：選範圍和金額來源、調整、確認後存好。
class BudgetSetupScreen extends StatefulWidget {
  const BudgetSetupScreen({
    super.key,
    required this.data,
    required this.history,
    this.categories = false,
  });

  final BudgetMonth data;
  final Future<BudgetHistory> history;

  /// 一打開就選「加上各分類」。
  final bool categories;

  @override
  State<BudgetSetupScreen> createState() => _BudgetSetupScreenState();
}

class _BudgetSetupScreenState extends State<BudgetSetupScreen> {
  final _ledger = PlanLedger();
  BudgetPlan? _plan;
  int _step = 0;
  bool _busy = false;
  bool _touched = false;
  String? _error;

  /// 別的裝置剛改過的分類，和現在帳上的金額。
  Map<String, num?>? _theirs;
  String _selected = '';

  @override
  void initState() {
    super.initState();
    widget.history.then((history) {
      if (!mounted) return;
      final plan = BudgetPlan(
        widget.data,
        history,
        withCategories: widget.categories || widget.data.lines.isNotEmpty,
      );
      // 還沒設過預算時，先帶入建議的金額；設過的先看現在的。
      if (widget.data.budgets.isEmpty) {
        plan.setBasis(
          history.months.isEmpty ? BudgetBasis.blank : BudgetBasis.usual,
        );
      }
      setState(() => _plan = plan);
    });
  }

  @override
  void dispose() {
    _plan?.dispose();
    super.dispose();
  }

  Future<void> _back() async {
    if (_busy) return;
    if (_step > 0) {
      return setState(() {
        _step--;
        _error = null;
        _theirs = null;
      });
    }
    if (_touched && !await PlanForm.leave(context)) return;
    if (mounted) Navigator.pop(context);
  }

  void _next() {
    final plan = _plan!;
    if (_step == 1) {
      if (plan.broken case final row?) {
        setState(() => _selected = row.id);
        return row.amount.need();
      }
      // 什麼都沒填時停在這裡，不讓人存一份空的。
      if (plan.data.budgets.isEmpty && plan.changes.isEmpty) {
        setState(() => _selected = '');
        return plan.total.amount.need();
      }
    }
    setState(() {
      _step++;
      _touched = true;
    });
  }

  Future<void> _save() async {
    final plan = _plan!;
    final changes = plan.changes;
    if (changes.isEmpty) return Navigator.pop(context);
    setState(() {
      _busy = true;
      _error = null;
      _theirs = null;
    });
    String? error;
    Map<String, num?>? theirs;
    try {
      await _ledger.run(
        () => saveBudgets(monthKey(widget.data.month), changes),
      );
    } on BudgetConflict catch (conflict) {
      // 並排寫出哪幾個不一樣。再按一次就是看過了，照這裡的存。
      error = trKey('uiAppPlanConflictForm');
      theirs = conflict.current;
      plan.refresh(theirs);
    } on BudgetPartial catch (partial) {
      // 已經存好的這次會略過，再按一次只會補上剩下的。
      plan.refresh({
        for (final change in changes.take(partial.done))
          change.categoryId: change.amount,
      });
      error = partial.done == 0
          ? planSaveError(partial.error)
          : '${trKey('uiAppPlanPartial', {'done': partial.done, 'left': partial.left.length})}'
                '${planSaveError(partial.error)}';
    } catch (e) {
      error = planSaveError(e);
    }
    if (!mounted) return;
    if (error == null) {
      apHaptic(ApHaptic.saved);
      return Navigator.pop(context, true);
    }
    setState(() {
      _busy = false;
      _error = error;
      _theirs = theirs;
    });
  }

  void _useTheirs() => setState(() {
    _plan!.refresh(_theirs!, take: true);
    _theirs = null;
    _error = null;
  });

  Widget _conflict(BudgetPlan plan, Map<String, num?> theirs) {
    String money(num? value) =>
        value == null ? trKey('uiAppPlanGoneShort') : planMoney(value);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PlanConflict(
        differences: [
          for (final MapEntry(:key, :value) in theirs.entries)
            (
              label: _name(key),
              theirs: money(value),
              mine: money(plan.row(key).amount.value),
            ),
        ],
        onTheirs: _useTheirs,
      ),
    );
  }

  String _name(String id) => id.isEmpty
      ? trKey('uiAppHomeCalcBudget')
      : widget.data.categories[id]?.name ?? trKey('uiAppPlanUnknownCategory');

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final title = trKey('uiAppPlanSetUpTitle', {
      'month': widget.data.month.month,
    });
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: plan == null
          ? ApScaffold(
              title: title,
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: ApSkeleton.rows(),
              ),
            )
          : ListenableBuilder(
              listenable: plan,
              builder: (context, _) => switch (_step) {
                0 => _page(
                  title,
                  BudgetScopeStep(plan: plan, onChanged: () => _touched = true),
                  trKey('uiAppPlanNext'),
                  _next,
                ),
                1 => ApScaffold(
                  title: trKey(
                    plan.withCategories
                        ? 'uiAppPlanStepAmounts'
                        : 'uiAppPlanStepTotal',
                  ),
                  body: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OtherLedgerNote(_ledger.id),
                      Expanded(
                        child: BudgetAmountStep(
                          plan: plan,
                          selected: plan.shown.any((row) => row.id == _selected)
                              ? _selected
                              : '',
                          onSelect: (id) => setState(() => _selected = id),
                          onNext: _next,
                        ),
                      ),
                    ],
                  ),
                ),
                _ => _page(
                  trKey('uiAppPlanStepCheck'),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_theirs case final theirs?) _conflict(plan, theirs),
                      BudgetCheckStep(plan: plan, name: _name),
                    ],
                  ),
                  trKey(
                    plan.changes.isEmpty
                        ? 'uiAppDone'
                        : _theirs != null
                        ? 'uiAppPlanSaveMine'
                        : 'uiAddSave',
                  ),
                  _save,
                ),
              },
            ),
    );
  }

  Widget _page(String title, Widget body, String label, VoidCallback action) =>
      ApScaffold(
        title: title,
        bottom: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: ApLayout.form - 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OtherLedgerNote(_ledger.id),
                if (_error != null) PlanError(_error!),
                ApButton(
                  key: const ValueKey('plan-save'),
                  label: label,
                  large: true,
                  busy: _busy,
                  onPressed: action,
                ),
              ],
            ),
          ),
        ),
        body: AbsorbPointer(
          absorbing: _busy,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: ApLayout.form - 32),
                child: body,
              ),
            ),
          ),
        ),
      );
}
