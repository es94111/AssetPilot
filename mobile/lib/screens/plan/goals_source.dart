import '../../api_client.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../transactions/tx_refs.dart';
import 'plan_models.dart';
import 'plan_save.dart';
import 'plan_source.dart';

/// 目標與貸款頁的內容。
class GoalsBook {
  GoalsBook({
    required this.goals,
    required this.loans,
    required this.refs,
    required this.today,
  });

  final List<Goal> goals;
  final List<Loan> loans;
  final TxRefs refs;
  final DateTime today;

  Goal? goal(String id) => goals.where((g) => g.id == id).firstOrNull;
  Loan? loan(String id) => loans.where((l) => l.id == id).firstOrNull;
}

Future<List<Goal>> listGoals() async => [
  for (final row in planRows(await ApiClient.instance.goals()))
    Goal.fromJson(row),
];

Future<List<Loan>> listLoans() async => [
  for (final row in planRows(await ApiClient.instance.repaymentPlans()))
    Loan.fromJson(row),
];

final goalTable = PlanTable<Goal>(
  list: listGoals,
  idOf: (goal) => goal.id,
  version: (goal) => goal.updatedAt,
  bodyOf: (goal) => goal.body,
  same: (goal, body) => goal.same(body),
  put: ApiClient.instance.updateGoal,
  delete: ApiClient.instance.deleteGoal,
);

final loanTable = PlanTable<Loan>(
  list: listLoans,
  idOf: (loan) => loan.id,
  version: (loan) => loan.updatedAt,
  bodyOf: (loan) => loan.body,
  same: (loan, body) => loan.same(body),
  put: ApiClient.instance.updateRepaymentPlan,
  delete: ApiClient.instance.deleteRepaymentPlan,
);

class GoalsSource extends PlanSource<GoalsBook> {
  @override
  Future<GoalsBook> fetch() async {
    final [goals, loans, categories, accounts] = await Future.wait([
      api.goals(),
      api.repaymentPlans(),
      api.categories(),
      api.accounts(),
    ]);
    int byDate(DateTime? a, DateTime? b) =>
        (a ?? DateTime(9999)).compareTo(b ?? DateTime(9999));
    return GoalsBook(
      // 還沒達成的在前面，日期近的先看到。
      goals: [for (final row in planRows(goals)) Goal.fromJson(row)]
        ..sort((a, b) {
          if (a.achieved != b.achieved) return a.achieved ? 1 : -1;
          return byDate(a.targetDate, b.targetDate);
        }),
      loans: [for (final row in planRows(loans)) Loan.fromJson(row)]
        ..sort((a, b) {
          if (a.done != b.done) return a.done ? 1 : -1;
          return byDate(a.nextDue, b.nextDue);
        }),
      refs: TxRefs(
        accounts: [for (final row in planRows(accounts)) Account.fromJson(row)],
        categories: [
          for (final row in planRows(categories)) Category.fromJson(row),
        ],
      ),
      today: LedgerClock.today(),
    );
  }
}
