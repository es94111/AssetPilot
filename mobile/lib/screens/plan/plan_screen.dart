import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart';
import 'budget_page.dart';
import 'budget_source.dart';
import 'goals_page.dart';
import 'goals_source.dart';
import 'recurring_page.dart';
import 'recurring_source.dart';

/// 「規劃」的三頁。順序和網頁的分頁相同。
enum PlanTab {
  budget('uiShellTabsBudget'),
  goals('uiShellTabsGoals'),
  recurring('uiShellTabsRecurring');

  const PlanTab(this.label);

  final String label;
}

/// 預算、目標與貸款、固定收支。三頁在同一個畫面切換，各自記住捲到哪裡。
class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key, required this.tab});

  final PlanTab tab;

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  late PlanTab _tab = widget.tab;
  final _budget = BudgetSource();
  final _goals = GoalsSource();
  final _recurring = RecurringSource();
  final _scroll = PageStorageBucket();

  @override
  void dispose() {
    _budget.dispose();
    _goals.dispose();
    _recurring.dispose();
    super.dispose();
  }

  void _show(PlanTab tab) => setState(() => _tab = tab);

  @override
  Widget build(BuildContext context) => ApScaffold(
    titleWidget: LedgerPageTitle(trKey('uiShellNavPlanning')),
    actions: const [ApHideAmountsButton()],
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApTabs(
          labels: [for (final tab in PlanTab.values) trKey(tab.label)],
          index: _tab.index,
          onChanged: (index) => _show(PlanTab.values[index]),
        ),
        Expanded(
          child: PageStorage(
            bucket: _scroll,
            child: KeyedSubtree(
              key: ValueKey(_tab),
              child: switch (_tab) {
                PlanTab.budget => BudgetPage(source: _budget, onTab: _show),
                PlanTab.goals => GoalsPage(source: _goals),
                PlanTab.recurring => RecurringPage(source: _recurring),
              },
            ),
          ),
        ),
      ],
    ),
  );
}
