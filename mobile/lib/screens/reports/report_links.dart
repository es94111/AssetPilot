import 'package:material_ui/material_ui.dart';

import '../../ui/page_transitions.dart';
import '../transactions/ledger_bound.dart';
import '../transactions/tx_filter.dart';
import '../transactions_screen.dart';
import 'report_data.dart';
import 'report_model.dart';

/// 從報表看對應的交易。條件和報表的算法相同，點進去的合計才會一樣：只看計入
/// 統計的，支出依發票品項分類。
TxFilter reportFilter(
  ReportKind kind,
  ReportRange range, {
  ReportGroup? group,
  ReportChild? child,
}) => TxFilter(
  from: DateTime.parse(range.from),
  to: DateTime.parse(range.to),
  type: kind.name,
  statsOnly: true,
  categoryId: child?.id ?? group?.id ?? '',
  reportShare: group != null && kind == ReportKind.expense,
  exact: child != null && child.direct && !group!.uncategorized,
);

void openTransactions(BuildContext context, TxFilter filter) =>
    Navigator.of(context).push<void>(
      ApPageRoute(
        builder: (_) => LedgerBound(
          builder: (_, switched) =>
              TransactionsScreen(initialFilter: switched ? null : filter),
        ),
      ),
    );
