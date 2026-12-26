import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../reports/report_links.dart';
import '../reports/report_model.dart';
import '../transactions/tx_filter.dart';
import 'board_model.dart';
import 'board_rows.dart';

/// 一列十二個月的明細，由新到舊。收入與支出可以再看那個月的交易。
Future<void> showBoardRow(
  BuildContext context,
  BoardTableData data,
  BoardRow row,
) async {
  final filter = await apShowSheet<TxFilter>(
    context,
    title: row.detail == null ? row.name : '${row.name}・${row.detail}',
    builder: (_) => _BoardRowSheet(data: data, row: row),
  );
  if (filter != null && context.mounted) openTransactions(context, filter);
}

/// 伺服器（reports/load.go）給沒有分類的紀錄的名稱。
const _uncategorized = '未分類';

/// 表格只有分類的名稱，看交易要用編號。同名的有兩個、或對不到時是 null，不猜。
@visibleForTesting
({String id, bool exact})? boardCategory(BoardRow row, List<dynamic> rows) {
  final flow = row.flow, line = row.line;
  if (flow == null || line == null || row.kind == BoardRowKind.section) {
    return null;
  }
  if (flow == BoardKind.income && line.name == boardDividends) return null;
  if (line.name == _uncategorized && line.parent == null) {
    return (id: txUncategorized, exact: false);
  }
  final own = [
    for (final row in rows.whereType<Map>())
      if (row['type'] == flow.name)
        (
          id: '${row['id']}',
          name: '${row['name']}',
          parent: '${row['parentId'] ?? ''}',
        ),
  ];
  String? only(String name, String parent) {
    final found = own.where((c) => c.name == name && c.parent == parent);
    return found.length == 1 ? found.single.id : null;
  }

  final group = only(line.parent ?? line.name, '');
  if (group == null) return null;
  if (line.parent == null) return (id: group, exact: false);
  if (line.direct) return (id: group, exact: true);
  final child = only(line.name, group);
  return child == null ? null : (id: child, exact: false);
}

class _BoardRowSheet extends StatefulWidget {
  const _BoardRowSheet({required this.data, required this.row});

  final BoardTableData data;
  final BoardRow row;

  @override
  State<_BoardRowSheet> createState() => _BoardRowSheetState();
}

class _BoardRowSheetState extends State<_BoardRowSheet> {
  /// 看交易的條件，月份另外加。還沒對到分類、或不能看交易時是 null。
  TxFilter Function(ReportRange range)? _filter;

  BoardRow get _row => widget.row;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  /// 年度月表永遠是個人帳本。正在看共用帳本時，交易頁是另一本帳，就不連過去。
  Future<void> _prepare() async {
    final api = ApiClient.instance, flow = _row.flow;
    if (flow == null || !api.isPersonalLedger) return;
    final kind = flow == BoardKind.income
        ? ReportKind.income
        : ReportKind.expense;
    if (_row.kind == BoardRowKind.section) {
      // 收入含現金股利時，交易的合計會對不起來。
      final dividends = _row.line!.children.any(
        (line) => line.name == boardDividends,
      );
      if (kind == ReportKind.income && dividends) return;
      return _show((range) => reportFilter(kind, range));
    }
    try {
      final found = boardCategory(_row, await api.categories());
      if (found == null) return;
      _show(
        (range) => TxFilter(
          from: DateTime.parse(range.from),
          to: DateTime.parse(range.to),
          type: kind.name,
          statsOnly: true,
          categoryId: found.id,
          exact: found.exact,
          reportShare: kind == ReportKind.expense,
        ),
      );
    } catch (_) {
      // 讀不到分類時只是不能點進去，十二個月的數字照樣看得到。
    }
  }

  void _show(TxFilter Function(ReportRange range) filter) {
    if (mounted) setState(() => _filter = filter);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: amountsHidden,
    builder: (context, _, _) {
      final data = widget.data, p = context.ap;
      Widget line(String label, String text, {VoidCallback? onTap}) => ApRow(
        title: label,
        amount: Text(
          text,
          semanticsLabel: text == hiddenAmount
              ? trKey('uiAppAmountHidden')
              : null,
        ),
        chevron: onTap != null,
        onTap: onTap,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(data.label, style: ApType.sub.copyWith(color: p.text2)),
          ),
          if (_row.totalText.isNotEmpty) line(data.totalName, _row.totalText),
          if (_row.ratioCell.isNotEmpty) line(data.ratioName, _row.ratioCell),
          Divider(height: 9, thickness: 1, color: p.line),
          for (var month = data.last; month >= 0; month--)
            line(
              data.monthHead(month),
              _month(month),
              onTap: _filter == null || (_row.values[month] ?? 0) == 0
                  ? null
                  : () => Navigator.pop(context, _filter!(_range(month))),
            ),
          if (data.warning != null && data.rough.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                data.warning!,
                style: ApType.sub.copyWith(color: p.text2),
              ),
            ),
          const SizedBox(height: 12),
        ],
      );
    },
  );

  /// 表格留白的地方，這裡寫清楚是 0 還是算不出來。
  String _month(int month) {
    final text = _row.month(month);
    if (text.isNotEmpty) return text;
    return _row.values[month] == null ? ratioText(null) : '0';
  }

  ReportRange _range(int month) {
    final first = '${widget.data.year}-${'${month + 1}'.padLeft(2, '0')}-01';
    return ReportRange(first, endOfMonth(first));
  }
}
