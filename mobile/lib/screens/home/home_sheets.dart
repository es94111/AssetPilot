import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_invites.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import '../ledger_screen.dart' show LedgerOption;
import '../transactions_screen.dart' show CashFlowType;
import 'home_actions.dart';
import 'home_cards.dart';
import 'home_controller.dart';
import 'home_data.dart';
import 'home_hero.dart' show routeDataOf;
import 'home_invites.dart' show inviteLines;

/// 「12 月怎麼算的」：大數字與結餘的算式，收入與支出可以點進去看明細。
Future<void> showHomeBreakdown(
  BuildContext context,
  HomeData data,
  HomeActions actions,
) => apShowSheet(
  context,
  title: trKey('uiAppHomeCalc', {'month': data.month.month}),
  builder: (context) {
    final budget = data.budget;
    void go(CashFlowType type) {
      Navigator.pop(context);
      actions.openCashFlow(type);
    }

    final over = budget != null && data.expense > budget.total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApRow(
          title: trKey('featuresCommonIncome'),
          amount: ApMoney.flow(data.income, ApFlow.income),
          chevron: true,
          onTap: () => go(CashFlowType.income),
        ),
        ApRow(
          title: trKey('featuresCommonExpense'),
          amount: ApMoney.flow(data.expense, ApFlow.expense),
          chevron: true,
          onTap: () => go(CashFlowType.expense),
        ),
        _Sum(trKey('uiAppHomeBalance'), data.net),
        if (budget != null) ...[
          const SizedBox(height: 16),
          ApRow(
            title: trKey('uiAppHomeCalcBudget'),
            amount: ApMoney(budget.total),
          ),
          ApRow(
            title: trKey('uiRouteSpent'),
            amount: ApMoney.flow(data.expense, ApFlow.expense),
          ),
          // 已經超出時固定支出不算進大數字，算式也不放。
          if (budget.fixedLeft > 0 && !over)
            ApRow(
              title: trKey('uiRouteFixed'),
              amount: ApMoney.flow(budget.fixedLeft, ApFlow.expense),
            ),
          _Sum(
            trKey(
              over
                  ? 'uiRouteOverTitle'
                  : budget.left < 0
                  ? 'uiRouteWillOverTitle'
                  : data.current
                  ? 'uiRouteCanSpendShort'
                  : 'uiAppChartRemaining',
            ),
            over ? data.expense - budget.total : budget.left.abs(),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  },
);

class _Sum extends StatelessWidget {
  const _Sum(this.label, this.value);

  final String label;
  final num value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Divider(
        height: 1,
        indent: 16,
        endIndent: 16,
        color: context.ap.lineStrong,
      ),
      ApRow(
        title: label,
        amount: ApMoney(value, style: ApType.amountRow),
      ),
    ],
  );
}

/// 航線的表格版。
Future<void> showHomeRouteTable(BuildContext context, HomeData data) =>
    apShowSheet(
      context,
      title: trKey('uiRouteTable', {'month': data.month.month}),
      scrollable: false,
      builder: (context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ApRouteTable(
          data: routeDataOf(data),
          hidden: amountsHidden.value,
        ),
      ),
    );

/// 全部要處理的事。沒給 [fixed] 就是現在的，首頁讀到新的會跟著變。
Future<void> showHomeTodos(
  BuildContext context,
  HomeController home,
  HomeActions actions, {
  HomeTodo? fixed,
  required bool readOnly,
}) => apShowSheet(
  context,
  title: trKey('uiAppHomeTodo'),
  builder: (_) => ListenableBuilder(
    listenable: Listenable.merge([home, LedgerInvites.instance]),
    builder: (context, _) {
      final todo = fixed ?? home.todo;
      final invites = _inviteRows(context, actions);
      final kinds = todo == null
          ? const <HomeTodoKind>[]
          : todoKinds(todo, readOnly: readOnly, invites: false);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...invites,
          for (final kind in kinds)
            if (todoText(kind, todo!) case final item)
              _todoRow(
                context,
                icon: item.icon,
                ink: context.ap.warn,
                title: item.text,
                action: item.action,
                onTap: () => actions.openTodo(kind, todo),
              ),
          // 還不知道有沒有，不能說沒有。
          if (todo == null)
            home.loading
                ? const HomeLoadingLines()
                : HomeSectionFailed(onRetry: actions.retry)
          else if (invites.isEmpty && kinds.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              child: Text(
                trKey('uiShellTodoEmpty'),
                textAlign: TextAlign.center,
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
            ),
        ],
      );
    },
  ),
);

/// 還沒回覆的邀請，排在最前面。
List<Widget> _inviteRows(BuildContext context, HomeActions actions) => [
  for (final (:title, :hint) in inviteLines(LedgerInvites.instance))
    _todoRow(
      context,
      icon: ApIcons.mail,
      // 邀請不是出錯，不用要留意的顏色。
      ink: context.ap.text2,
      title: title,
      hint: hint,
      action: trKey('uiLedgersJoinLook'),
      onTap: actions.openInvites,
    ),
];

Widget _todoRow(
  BuildContext context, {
  required IconData icon,
  required Color ink,
  required String title,
  String? hint,
  required String action,
  required VoidCallback onTap,
}) => ApRow(
  leading: Icon(icon, size: 22, color: ink),
  title: title,
  subtitle: hint,
  trailing: Text(
    action,
    style: ApType.body.copyWith(
      color: context.ap.accentText,
      fontWeight: FontWeight.w600,
    ),
  ),
  onTap: () {
    Navigator.pop(context);
    onTap();
  },
);

/// 切換帳本。還沒回覆的邀請也列在這裡，點了和「管理帳本」去同一頁。
Future<void> showHomeLedgers(
  BuildContext context, {
  required Future<List<LedgerOption>> Function() load,
  required String activeId,
  required ValueChanged<LedgerOption> onSelect,
  required VoidCallback onManage,
}) => apShowSheet(
  context,
  title: trKey('ledgerSwitchTitle'),
  builder: (_) => _Ledgers(
    load: load,
    activeId: activeId,
    onSelect: onSelect,
    onManage: onManage,
  ),
);

class _Ledgers extends StatefulWidget {
  const _Ledgers({
    required this.load,
    required this.activeId,
    required this.onSelect,
    required this.onManage,
  });

  final Future<List<LedgerOption>> Function() load;
  final String activeId;
  final ValueChanged<LedgerOption> onSelect;
  final VoidCallback onManage;

  @override
  State<_Ledgers> createState() => _LedgersState();
}

class _LedgersState extends State<_Ledgers> {
  late Future<List<LedgerOption>> _rows = widget.load();

  // 個人帳本沒有選過時，記住的編號是空的。
  bool _active(LedgerOption ledger) =>
      ledger.id == widget.activeId ||
      (widget.activeId.isEmpty && ledger.isPersonal);

  @override
  void initState() {
    super.initState();
    unawaited(LedgerInvites.instance.refresh(force: true));
  }

  void _manage() {
    Navigator.pop(context);
    widget.onManage();
  }

  Widget _invites() => ListenableBuilder(
    listenable: LedgerInvites.instance,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (:title, :hint) in inviteLines(LedgerInvites.instance))
          ApRow(title: title, subtitle: hint, chevron: true, onTap: _manage),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _rows,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return ApSkeleton.rows(count: 2);
      }
      if (snapshot.hasError) {
        return ApErrorState(
          onRetry: () => setState(() => _rows = widget.load()),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final ledger in snapshot.data!)
            Semantics(
              selected: _active(ledger),
              child: ApRow(
                title: ledger.displayName,
                subtitle: ledger.readOnly ? trKey('uiAppHomeReadOnly') : null,
                trailing: SizedBox.square(
                  dimension: 22,
                  child: _active(ledger)
                      ? Icon(
                          ApIcons.check,
                          size: 22,
                          color: context.ap.accentText,
                        )
                      : null,
                ),
                onTap: () {
                  Navigator.pop(context);
                  if (!_active(ledger)) widget.onSelect(ledger);
                },
              ),
            ),
          _invites(),
          Divider(height: 1, color: context.ap.line),
          ApRow(
            title: trKey('uiAppHomeManageLedgers'),
            chevron: true,
            onTap: _manage,
          ),
        ],
      );
    },
  );
}
