import 'package:material_ui/material_ui.dart';

import '../transactions/ledger_bound.dart';
import '../transactions_screen.dart';

/// 從首頁打開的交易清單。
///
/// 換了帳本以後，原本的日期與分類是另一本帳的，所以整頁換成新帳本的清單。
class HomeTransactions extends StatelessWidget {
  const HomeTransactions({
    super.key,
    this.cashFlow,
    this.day,
    this.categoryId,
    this.onLedgerChanged,
  });

  final ({DateTime month, CashFlowType type})? cashFlow;
  final DateTime? day;
  final String? categoryId;
  final VoidCallback? onLedgerChanged;

  @override
  Widget build(BuildContext context) => LedgerBound(
    builder: (_, switched) => TransactionsScreen(
      initialCashFlow: switched ? null : cashFlow,
      initialDateFrom: switched ? null : day,
      initialDateTo: switched ? null : day,
      initialCategoryId: switched ? null : categoryId,
      categorySourceReport: !switched && categoryId != null,
      onLedgerChanged: onLedgerChanged,
    ),
  );
}
