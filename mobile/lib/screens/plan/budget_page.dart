import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../home/home_transactions.dart';
import '../transactions_screen.dart' show CashFlowType;
import 'budget_fixed.dart';
import 'budget_hero.dart';
import '../transactions/tx_category_picker.dart';
import '../transactions/tx_refs.dart';
import 'budget_history.dart';
import 'budget_math.dart';
import 'budget_rows.dart';
import 'budget_save.dart';
import 'budget_setup.dart';
import 'budget_sheet.dart';
import 'budget_source.dart';
import 'plan_add.dart';
import 'plan_amount.dart';
import 'plan_save.dart';
import 'plan_screen.dart';
import 'plan_widgets.dart';

/// 預算：還能花多少、每個分類剩多少、沒設預算的花了多少。
class BudgetPage extends StatefulWidget {
  const BudgetPage({super.key, required this.source, required this.onTab});

  final BudgetSource source;
  final ValueChanged<PlanTab> onTab;

  @override
  State<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends State<BudgetPage> {
  BudgetSource get _source => widget.source;
  bool _copying = false;

  bool get _readOnly => ApiClient.instance.activeLedgerReadOnly;

  @override
  Widget build(BuildContext context) => PlanBody<BudgetMonth>(
    source: _source,
    storage: 'plan-budget',
    header: BudgetHero(
      source: _source,
      data: null,
      readOnly: _readOnly,
      onSetTotal: () {},
    ),
    builder: (context, data, wide) {
      final copy = _readOnly
          ? const <BudgetChange>[]
          : copyChanges(
              from: data.previous,
              current: data.budgets,
              categories: data.categories,
            );
      final hero = BudgetHero(
        source: _source,
        data: data,
        readOnly: _readOnly,
        onSetTotal: () => _edit(data, ''),
      );
      final others = data.others.isEmpty
          ? null
          : UnbudgetedCard(
              data: data,
              onSet: _readOnly ? null : (item) => _edit(data, item.id),
              onOpen: (item) => _openTransactions(data, item.id),
            );
      final fixed = _fixedCard(data);
      if (data.budgets.isEmpty) {
        return [hero, _empty(data, copy), ?fixed, ?others];
      }
      final left = [
        if (data.total == null && data.lines.isNotEmpty)
          BudgetSumCard(data: data),
        if (data.lines.isNotEmpty) _lines(data) else _onlyTotal(data),
        if (copy.isNotEmpty) _copyButton(data, copy),
        if (!_readOnly && data.lines.isNotEmpty) _setUpAgain(data),
      ];
      final right = [?fixed, ?others];
      if (!wide) return [hero, ...left, ...right];
      return [
        hero,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: PlanColumn(left)),
            const SizedBox(width: 16),
            Expanded(child: PlanColumn(right)),
          ],
        ),
      ];
    },
  );

  Widget _lines(BudgetMonth data) {
    Widget row(BudgetLine line) => BudgetRow(
      line: line,
      current: data.home.current,
      onTap: () => _openLine(data, line),
      onAdjust: _readOnly || !data.home.current
          ? null
          : () => _edit(data, line.budget.categoryId!),
    );
    // 固定支出排最後，子分類跟著父分類走。
    final fixed = data.lines.indexWhere(
      (line) => !line.nested && line.pace == BudgetPace.fixed,
    );
    return ApCard.rows(
      header: ApCardHeader(
        title: trKey('uiAppPlanCategories'),
        trailing: _readOnly
            ? null
            : PlanAdd(
                label: trKey('uiAppPlanAddCategory'),
                onPressed: () => _add(data),
              ),
      ),
      rows: [
        for (final (index, line) in data.lines.indexed)
          if (index == fixed && index > 0)
            BudgetFixedGroup(child: row(line))
          else
            row(line),
      ],
    );
  }

  Widget _setUpAgain(BudgetMonth data) => Center(
    child: ApButton.outline(
      label: trKey('uiAppPlanAdjustAll', {'month': data.month.month}),
      onPressed: () => _setUp(data),
    ),
  );

  /// 選一個分類再填金額。已經有預算的就是調整。
  Future<void> _add(BudgetMonth data) async {
    final picked = await txPickCategory(
      context,
      refs: TxRefs(accounts: const [], categories: [...data.categories.values]),
      kinds: const ['expense'],
      parents: true,
      title: trKey('uiAppPlanPickCategory'),
    );
    if (picked != null && mounted) await _edit(data, picked.id);
  }

  /// 只設了總預算：可以到此為止，也可以再分到各分類。
  Widget _onlyTotal(BudgetMonth data) => ApCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(trKey('uiAppPlanCategories'), style: ApType.section),
        const SizedBox(height: 4),
        Text(
          trKey(_readOnly ? 'uiAppPlanNoLines' : 'uiAppPlanOnlyTotal'),
          style: ApType.body.copyWith(color: context.ap.text2),
        ),
        if (!_readOnly) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ApButton.outline(
                label: trKey('uiAppPlanAddLines'),
                onPressed: () => _setUp(data, categories: true),
              ),
              ApButton.text(
                label: trKey('uiAppPlanAdjustTotal'),
                onPressed: () => _edit(data, ''),
              ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _empty(BudgetMonth data, List<BudgetChange> copy) => ApCard(
    child: Column(
      children: [
        ApEmptyState(
          title: trKey('uiAppPlanEmpty', {'month': data.month.month}),
          message: _readOnly ? null : trKey('uiAppPlanEmptyBody'),
          actionLabel: _readOnly ? null : trKey('uiAppPlanSetUp'),
          onAction: () => _setUp(data),
        ),
        if (copy.isNotEmpty) _copyButton(data, copy),
      ],
    ),
  );

  Widget _copyButton(BudgetMonth data, List<BudgetChange> copy) => Center(
    child: ApButton.text(
      icon: ApIcons.copy,
      busy: _copying,
      label: trKey(
        data.budgets.isEmpty ? 'uiAppPlanCopy' : 'uiAppPlanCopyMissing',
        {
          'month': DateTime(data.month.year, data.month.month - 1).month,
          'count': copy.length,
        },
      ),
      onPressed: () => unawaited(_copy(data, copy)),
    ),
  );

  /// 固定支出占總預算幾成、這個月還有哪幾筆。過去的月份不用看。
  Widget? _fixedCard(BudgetMonth data) {
    final fixed = BudgetFixed(data);
    if (!data.home.current || !fixed.any) return null;
    return BudgetFixedCard(
      fixed: fixed,
      budget: data.home.budget?.total ?? 0,
      today: data.home.today,
      onOpen: () => widget.onTab(PlanTab.recurring),
    );
  }

  // ── 動作 ───────────────────────────────────────────────────

  void _openTransactions(BudgetMonth data, String categoryId) => unawaited(
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => HomeTransactions(
          cashFlow: (month: data.month, type: CashFlowType.expense),
          categoryId: categoryId.isEmpty ? '__uncategorized__' : categoryId,
        ),
      ),
    ),
  );

  Future<void> _openLine(BudgetMonth data, BudgetLine line) async {
    final action = await showBudgetLine(
      context,
      data: data,
      line: line,
      readOnly: _readOnly,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case BudgetLineAction.adjust:
        await _edit(data, line.budget.categoryId!);
      case BudgetLineAction.transactions:
        _openTransactions(data, line.budget.categoryId!);
      case BudgetLineAction.delete:
        await _delete(data, line);
    }
  }

  /// 改一個分類（空字串是總預算）的金額。
  Future<void> _edit(BudgetMonth data, String categoryId) async {
    if (_readOnly) return;
    final ledger = PlanLedger();
    // 建議的金額讀得到就給，讀不到不擋住輸入。
    final history = await _source
        .history(data.month)
        .timeout(
          const Duration(milliseconds: 800),
          onTimeout: () => BudgetHistory.none,
        );
    if (!mounted) return;
    final category = data.categories[categoryId];
    num? of(Iterable<dynamic> budgets) => [
      for (final b in budgets)
        if ((b.categoryId ?? '') == categoryId) b.amount as num,
    ].firstOrNull;
    var before = of(data.budgets);
    final past = history.of(
      categoryId,
      child: category != null && !category.isParent,
    );
    final used = data.budgets
        .where((b) => (b.categoryId ?? '') == categoryId)
        .firstOrNull;
    final hints = <AmountHint>[
      if (used != null && used.used > used.amount)
        (
          label: trKey('uiAppPlanHintEnough'),
          value: (used.used / 100).ceil() * 100,
        ),
      if (suggestBudget(BudgetBasis.usual, past) case final usual?)
        (label: trKey('uiAppPlanHintUsual'), value: usual),
      if (history.lastRecorded)
        if (suggestBudget(BudgetBasis.lastMonth, past) case final last?)
          (label: trKey('uiAppPlanHintLast'), value: last),
      if (of(data.previous) case final last? when last != before)
        (label: trKey('uiAppPlanHintLastBudget'), value: last),
    ];
    final name = categoryId.isEmpty
        ? trKey('uiBudgetTotalName')
        : category?.name ?? trKey('uiAppPlanUnknownCategory');
    final saved = await pickAmount(
      context,
      title: trKey('uiAppPlanBudgetTitle', {
        'month': data.month.month,
        'name': name,
      }),
      value: before,
      note: _pastText(past),
      hints: {for (final hint in hints) hint.value: hint}.values.toList(),
      saveLabel: trKey(before == null ? 'uiAddSave' : 'uiAddSaveEdit'),
      onSave: (value) async {
        try {
          await ledger.run(
            () => saveBudgets(monthKey(data.month), [
              BudgetChange(categoryId, before, value.round()),
            ]),
          );
        } on BudgetConflict catch (conflict) {
          before = conflict.current.values.first;
          throw AmountConflict(before);
        } on BudgetPartial catch (partial) {
          return planSaveError(partial.error);
        } catch (error) {
          return planSaveError(error);
        }
        return null;
      },
    );
    if (saved == null || !mounted) return;
    unawaited(apHaptic(ApHaptic.saved));
    apToast(
      context,
      categoryId.isEmpty
          ? trKey('uiAppPlanTotalSaved', {'amount': planMoney(saved)})
          : trKey('uiAppPlanBudgetSaved', {
              'name': name,
              'amount': planMoney(saved),
            }),
    );
    await _source.load();
  }

  String? _pastText(List<num> past) => past.every((v) => v == 0)
      ? null
      : trKey('uiAppPlanPast', {
          'count': past.length,
          'amounts': [for (final v in past.reversed) formatMoney(v)].join('／'),
        });

  Future<void> _delete(BudgetMonth data, BudgetLine line) async {
    final ledger = PlanLedger();
    final name = budgetName(line);
    final sure = await apConfirm(
      context,
      title: trKey('uiAppPlanDeleteBudget', {
        'month': data.month.month,
        'name': name,
        'amount': planMoney(line.budget.amount),
      }),
      message: trKey('uiAppPlanDeleteBudgetBody'),
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!sure || !mounted) return;
    final error = await _apply(ledger, data, [
      BudgetChange(line.budget.categoryId!, line.budget.amount, null),
    ]);
    if (!mounted) return;
    if (error != null) return apToast(context, error, kind: ApToastKind.error);
    apToast(
      context,
      trKey('uiAppPlanBudgetDeleted', {'name': name}),
      onAction: () => _undo(ledger, data, [
        BudgetChange(line.budget.categoryId!, null, line.budget.amount.round()),
      ]),
    );
  }

  Future<void> _copy(BudgetMonth data, List<BudgetChange> changes) async {
    final ledger = PlanLedger();
    setState(() => _copying = true);
    final error = await _apply(ledger, data, changes);
    if (!mounted) return;
    setState(() => _copying = false);
    if (error != null) return apToast(context, error, kind: ApToastKind.error);
    apToast(
      context,
      trKey('uiAppPlanCopied', {'count': changes.length}),
      onAction: () => _undo(ledger, data, [
        for (final change in changes)
          BudgetChange(change.categoryId, change.amount, null),
      ]),
    );
  }

  Future<void> _undo(
    PlanLedger ledger,
    BudgetMonth data,
    List<BudgetChange> changes,
  ) async {
    final error = await _apply(ledger, data, changes);
    if (!mounted) return;
    apToast(
      context,
      error ?? trKey('uiAppPlanRestored'),
      kind: error == null ? ApToastKind.success : ApToastKind.error,
    );
  }

  /// 存好並重讀。回傳要給使用者看的錯誤，成功是 null。
  Future<String?> _apply(
    PlanLedger ledger,
    BudgetMonth data,
    List<BudgetChange> changes,
  ) async {
    String? message;
    try {
      await ledger.run(() => saveBudgets(monthKey(data.month), changes));
    } on BudgetConflict {
      message = trKey('uiAppPlanChanged');
    } on BudgetPartial catch (partial) {
      message = partial.done == 0
          ? planSaveError(partial.error)
          : trKey('uiAppPlanPartial', {
              'done': partial.done,
              'left': partial.left.length,
            });
    } catch (error) {
      message = planSaveError(error);
    }
    if (mounted) await _source.load();
    return message;
  }

  Future<void> _setUp(BudgetMonth data, {bool categories = false}) async {
    if (_readOnly) return;
    final saved = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => BudgetSetupScreen(
          data: data,
          history: _source.history(data.month),
          categories: categories,
        ),
      ),
    );
    if (saved != true || !mounted) return;
    apToast(context, trKey('uiAppPlanAllSaved', {'month': data.month.month}));
    await _source.load();
  }
}
