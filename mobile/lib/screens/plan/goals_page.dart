import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import 'goal_detail.dart';
import 'goal_form.dart';
import 'goal_rows.dart';
import 'goals_source.dart';
import 'loan_detail.dart';
import 'loan_form.dart';
import 'plan_add.dart';
import 'plan_widgets.dart';

/// 目標與貸款：離目標還差多少、每月要存多少；貸款什麼時候還清、下次繳多少。
class GoalsPage extends StatefulWidget {
  const GoalsPage({super.key, required this.source});

  final GoalsSource source;

  @override
  State<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends State<GoalsPage> {
  bool get _readOnly => ApiClient.instance.activeLedgerReadOnly;

  Future<void> _push(Widget screen, {bool dialog = false}) async {
    final message = await Navigator.of(context, rootNavigator: dialog)
        .push<String>(
          MaterialPageRoute(fullscreenDialog: dialog, builder: (_) => screen),
        );
    if (message == null || !mounted) return;
    apToast(context, message);
    await widget.source.load();
  }

  @override
  Widget build(BuildContext context) => PlanBody<GoalsBook>(
    source: widget.source,
    storage: 'plan-goals',
    builder: (context, book, wide) {
      void addGoal() =>
          unawaited(_push(GoalFormScreen(refs: book.refs), dialog: true));
      void addLoan() => unawaited(_push(const LoanFormScreen(), dialog: true));
      if (book.goals.isEmpty && book.loans.isEmpty) {
        return [
          ApCard(
            child: Column(
              children: [
                ApEmptyState(
                  title: trKey('uiAppPlanGoalsEmpty'),
                  message: _readOnly ? null : trKey('uiAppPlanGoalsEmptyBody'),
                  actionLabel: _readOnly ? null : trKey('featuresGoalsNewGoal'),
                  onAction: addGoal,
                ),
                if (!_readOnly)
                  ApButton.text(
                    label: trKey('uiAppPlanAddLoan'),
                    onPressed: addLoan,
                  ),
              ],
            ),
          ),
        ];
      }
      final goals = _section(
        title: 'featuresGoalsSavingsTitle',
        add: 'uiAppPlanAddGoal',
        empty: _readOnly ? 'uiGoalsEmpty' : 'uiAppPlanNoGoals',
        onAdd: addGoal,
        rows: [
          for (final goal in book.goals)
            GoalRow(
              goal: goal,
              today: book.today,
              onTap: () => unawaited(
                _push(GoalDetail(source: widget.source, id: goal.id)),
              ),
            ),
        ],
      );
      final loans = _section(
        title: 'uiAppPlanLoans',
        add: 'uiAppPlanAddLoan',
        empty: _readOnly ? 'uiGoalsPlanEmpty' : 'uiAppPlanNoLoans',
        onAdd: addLoan,
        rows: [
          for (final loan in book.loans)
            LoanRow(
              loan: loan,
              today: book.today,
              onTap: () => unawaited(
                _push(LoanDetail(source: widget.source, id: loan.id)),
              ),
            ),
        ],
      );
      if (!wide) return [goals, loans];
      return [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: goals),
            const SizedBox(width: 16),
            Expanded(child: loans),
          ],
        ),
      ];
    },
  );

  Widget _section({
    required String title,
    required String add,
    required String empty,
    required VoidCallback onAdd,
    required List<Widget> rows,
  }) => ApCard.rows(
    dividerInset: 16,
    header: ApCardHeader(
      title: trKey(title),
      trailing: _readOnly ? null : PlanAdd(label: trKey(add), onPressed: onAdd),
    ),
    rows: rows.isEmpty
        ? [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                trKey(empty),
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
            ),
          ]
        : rows,
  );
}
