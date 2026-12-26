import '../../l10n.dart';
import '../plan/plan_widgets.dart' show planMoney;
import 'board_model.dart';

/// 表格裡一列是哪一種，決定底色與字的粗細。
enum BoardRowKind { section, group, child, result, ratio }

/// 畫在表格裡的一列。
class BoardRow {
  const BoardRow({
    required this.kind,
    required this.id,
    required this.name,
    required this.values,
    this.detail,
    this.line,
    this.total,
    this.ratio,
    this.flow,
  });

  /// 收入、支出、資產、負債那一列，和結餘、總資產。
  BoardRow.line(
    BoardLine this.line, {
    required this.kind,
    String? name,
    this.flow,
  }) : id = line.id,
       name = name ?? line.name,
       values = line.values,
       detail = line.detail,
       total = line.total,
       ratio = line.ratio;

  /// 儲蓄率、總資產月成長：每一格都是百分比，[total] 是全年的。
  const BoardRow.ratio(this.id, this.name, this.values, [this.total])
    : kind = BoardRowKind.ratio,
      detail = null,
      line = null,
      ratio = null,
      flow = null;

  final BoardRowKind kind;
  final String id, name;
  final String? detail;
  final List<num?> values;
  final BoardLine? line;
  final num? total, ratio;

  /// 收入或支出的列，可以看對應的交易。其他是 null。
  final BoardKind? flow;

  bool get expandable =>
      line != null &&
      kind != BoardRowKind.section &&
      kind != BoardRowKind.result &&
      line!.children.isNotEmpty;

  bool get strong =>
      kind == BoardRowKind.section || kind == BoardRowKind.result;

  /// 這個月要寫什麼。還沒到、算不出來、分類那個月沒有收支的都留白，和網頁相同。
  String month(int index) {
    final value = values[index];
    if (value == null) return '';
    if (kind == BoardRowKind.ratio) return ratioText(value);
    return value == 0 && !strong ? '' : planMoney(value);
  }

  String get totalText => switch (total) {
    null => '',
    final total when kind == BoardRowKind.ratio => ratioText(total),
    final total => planMoney(total),
  };

  String get ratioCell => switch (kind) {
    BoardRowKind.ratio => '',
    BoardRowKind.result when ratio == null => '',
    _ => ratioText(ratio),
  };
}

/// 一張年度表。
class BoardTableData {
  const BoardTableData({
    required this.title,
    required this.label,
    required this.year,
    required this.last,
    required this.totalName,
    required this.ratioName,
    required this.rows,
    this.note,
    this.warning,
    this.rough = const [],
  });

  final String title;

  /// 報讀軟體用的名稱，寫出是哪一年。
  final String label;
  final int year, last;
  final String totalName, ratioName;

  /// 每一區和它的第一層。更裡面的展開時才加進來。
  final List<BoardRow> rows;
  final String? note;

  /// 數字不完整時的說明。
  final String? warning;

  /// 不完整的月份，1 月是 0，月份後面加上＊。
  final List<int> rough;

  Set<String> get groups => {
    for (final row in rows)
      if (row.expandable) row.id,
  };

  String monthName(int month) => trKey('uiChartMonth', {'month': month + 1});
  String monthHead(int month) =>
      '${monthName(month)}${rough.contains(month) ? '＊' : ''}';

  /// 展開 [open] 之後的每一列。
  List<BoardRow> visible(Set<String> open) => [
    for (final row in rows) ...[
      row,
      if (open.contains(row.id))
        for (final child in row.line!.children)
          BoardRow.line(child, kind: BoardRowKind.child, flow: row.flow),
    ],
  ];
}

List<BoardRow> _section(BoardLine line, String name, [BoardKind? flow]) => [
  BoardRow.line(line, kind: BoardRowKind.section, name: name, flow: flow),
  for (final child in line.children)
    BoardRow.line(child, kind: BoardRowKind.group, flow: flow),
];

/// 每月收支：收入、支出、結餘、儲蓄率。
BoardTableData flowTable(Board board) => BoardTableData(
  title: trKey('uiBoardFlow'),
  label: trKey('uiBoardFlowLabel', {'year': board.year}),
  note: board.dividends > 0 ? trKey('uiBoardDividendNote') : null,
  year: board.year,
  last: board.last,
  totalName: trKey('uiChartTotal'),
  ratioName: trKey('uiChartShare'),
  rows: [
    ..._section(board.income, trKey('uiChartIncome'), BoardKind.income),
    ..._section(board.expense, trKey('uiChartExpense'), BoardKind.expense),
    BoardRow.line(
      board.net,
      kind: BoardRowKind.result,
      name: trKey('uiChartNet'),
    ),
    BoardRow.ratio(
      'saving',
      trKey('uiBoardSavingRate'),
      board.saving,
      board.savingYear,
    ),
  ],
);

/// 每月資產與負債：資產、負債、總資產、月成長。[asking] 是還在等收盤價。
BoardTableData stockTable(Board board, {required bool asking}) {
  // 沒有算進總資產的說明，和首頁總資產的寫法相同。
  final left = [
    if (board.rough.isNotEmpty)
      trKey(asking ? 'uiBoardPricesPending' : 'uiBoardPricesMissing', {
        'months': monthList(board.rough),
      }),
    if (board.missingRates.isNotEmpty)
      trKey('uiHomeNetWorthNoRate', {
        'currencies': board.missingRates.join('、'),
      }),
    if (board.unpricedStocks > 0)
      trKey('uiHomeNetWorthUnpriced', {'count': board.unpricedStocks}),
  ];
  return BoardTableData(
    title: trKey('uiBoardStock'),
    label: trKey('uiBoardStockLabel', {'year': board.year}),
    note: trKey('uiBoardStockNote'),
    warning: left.isEmpty ? null : left.join('\n'),
    rough: board.rough,
    year: board.year,
    last: board.last,
    totalName: trKey('uiBoardYearChange'),
    ratioName: trKey('uiBoardYearRatio'),
    rows: [
      ..._section(board.asset, trKey('uiBoardAsset')),
      ..._section(board.debt, trKey('uiBoardDebt')),
      BoardRow.line(
        board.worth,
        kind: BoardRowKind.result,
        name: trKey('uiHomeNetWorthTitle'),
      ),
      BoardRow.ratio('growth', trKey('uiBoardGrowth'), board.growth),
    ],
  );
}
