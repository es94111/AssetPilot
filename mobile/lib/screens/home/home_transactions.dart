import 'package:material_ui/material_ui.dart';

import '../transactions/ledger_bound.dart';
import '../transactions/tx_filter.dart';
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
    this.filter,
    this.onLedgerChanged,
  });

  final ({DateTime month, CashFlowType type})? cashFlow;
  final DateTime? day;
  final String? categoryId;

  /// 直接給整組條件，不用上面三個。
  final TxFilter? filter;
  final VoidCallback? onLedgerChanged;

  @override
  Widget build(BuildContext context) => LedgerBound(
    builder: (_, switched) => TransactionsScreen(
      initialFilter: switched ? null : filter,
      initialCashFlow: switched ? null : cashFlow,
      initialDateFrom: switched ? null : day,
      initialDateTo: switched ? null : day,
      initialCategoryId: switched ? null : categoryId,
      categorySourceReport: !switched && categoryId != null,
      onLedgerChanged: onLedgerChanged,
    ),
  );
}
