import 'package:flutter/foundation.dart';

import '../stocks/invest_models.dart' show jsonNumber, jsonRows, jsonText;
import '../stocks/performance/report.dart' show jsRound;

/// 年度月表的計算，和網頁的 `components/features/info-board/model.ts` 相同，兩邊用
/// 同一組例子測試。還沒到的月份一律是 null，畫面留白，不會被當成 0。

enum BoardKind { income, expense, asset, debt }

/// 一列：十二個月的數字、合計與比例。
@immutable
class BoardLine {
  const BoardLine({
    required this.id,
    required this.name,
    required this.values,
    required this.total,
    this.ratio,
    this.children = const [],
    this.detail,
    this.parent,
    this.direct = false,
  });

  final String id, name;
  final List<num?> values;

  /// 收支是全年合計；資產與負債是今年增減（最近一個月減一月）。
  final num total;

  /// 收支是占這一區的比例；資產與負債是今年增減的比例。算不出來是 null。
  final num? ratio;
  final List<BoardLine> children;

  /// 只有一個子分類時寫在名稱下面，不必展開。
  final String? detail;

  /// 子分類屬於哪一個父分類。
  final String? parent;

  /// 直接記在父分類的那一列，沒有選子分類。
  final bool direct;

  BoardLine _with({num? ratio, List<BoardLine>? children, String? detail}) =>
      BoardLine(
        id: id,
        name: name,
        values: values,
        total: total,
        ratio: ratio ?? this.ratio,
        children: children ?? this.children,
        detail: detail ?? this.detail,
        parent: parent,
        direct: direct,
      );
}

/// 伺服器（reports/infoboard_rows.go）給現金股利那一列的名稱。
const boardDividends = '現金股利';

num? _divide(num part, num whole) => whole > 0 ? part / whole : null;

@immutable
class Board {
  const Board({
    required this.year,
    required this.last,
    required this.recorded,
    required this.pricesPending,
    required this.rough,
    required this.missingRates,
    required this.unpricedStocks,
    required this.dividends,
    required this.income,
    required this.expense,
    required this.asset,
    required this.debt,
    required this.net,
    required this.saving,
    required this.savingYear,
    required this.worth,
    required this.growth,
  });

  /// [nameOf]：資產與負債的分組名稱要怎麼寫。
  factory Board.fromJson(
    Map<String, dynamic> json, {
    String Function(String group)? nameOf,
  }) {
    final last = jsonNumber(json['visibleThroughMonthIndex'])!.toInt();
    List<num?> months(num? Function(int month) value) => [
      for (var i = 0; i < 12; i++) i > last ? null : value(i),
    ];
    List<num?> add(Iterable<List<num?>> rows) =>
        months((i) => rows.fold<num>(0, (sum, row) => sum + (row[i] ?? 0)));
    BoardLine line(
      BoardKind kind,
      String id,
      String name,
      List<num?> values, {
      List<BoardLine> children = const [],
      String? parent,
      bool direct = false,
    }) {
      // 餘額類全年加總沒有意義，看今年多了還是少了。
      final balance = kind == BoardKind.asset || kind == BoardKind.debt;
      final first = values.first ?? 0;
      final total = balance
          ? (values[last] ?? 0) - first
          : values.fold<num>(0, (sum, value) => sum + (value ?? 0));
      return BoardLine(
        id: id,
        name: name,
        values: values,
        total: total,
        ratio: balance ? _divide(total, first) : null,
        children: children,
        parent: parent,
        direct: direct,
      );
    }

    final sections = jsonRows(json['sections'], (row) => row);
    BoardLine section(BoardKind kind) {
      final rows = jsonRows(
        sections
            .where((section) => section['tone'] == kind.name)
            .firstOrNull?['rows'],
        (row) => (
          group: jsonText(row['group']),
          item: jsonText(row['item']),
          values: [
            for (final value in row['values'] as List) jsonNumber(value),
          ],
        ),
      );
      // 沒有 group 的是父分類自己的紀錄，和它的子分類放在同一組。
      final groups =
          <String, List<({String group, String item, List<num?> values})>>{};
      for (final row in rows) {
        (groups[row.group.isEmpty ? row.item : row.group] ??= []).add(row);
      }
      final lines = [
        for (final MapEntry(key: name, value: members) in groups.entries)
          () {
            final children = [
              for (final row in members)
                line(
                  kind,
                  '${kind.name}/$name/${row.group.isEmpty ? '' : row.item}',
                  row.item,
                  add([row.values]),
                  parent: name,
                  direct: row.group.isEmpty,
                ),
            ];
            final only = members.length == 1 ? members.single : null;
            final own = line(
              kind,
              '${kind.name}/$name',
              kind == BoardKind.asset || kind == BoardKind.debt
                  ? nameOf?.call(name) ?? name
                  : name,
              add(children.map((child) => child.values)),
              children: only == null ? children : const [],
            );
            return only == null || only.group.isEmpty
                ? own
                : own._with(detail: only.item);
          }(),
      ];
      return line(
        kind,
        kind.name,
        '',
        add(lines.map((line) => line.values)),
        children: lines,
      );
    }

    BoardLine share(BoardLine whole) {
      BoardLine set(BoardLine line) => line._with(
        ratio: _divide(line.total, whole.total),
        children: [for (final child in line.children) set(child)],
      );
      return set(whole);
    }

    List<num?> minus(BoardLine a, BoardLine b) =>
        months((i) => (a.values[i] ?? 0) - (b.values[i] ?? 0));

    final income = share(section(BoardKind.income));
    final expense = share(section(BoardKind.expense));
    final asset = section(BoardKind.asset), debt = section(BoardKind.debt);
    final net = line(BoardKind.income, 'net', '', minus(income, expense));
    final worth = line(BoardKind.asset, 'worth', '', minus(asset, debt));
    return Board(
      year: jsonNumber(json['year'])!.toInt(),
      last: last,
      recorded: json['hasRecordedData'] == true,
      pricesPending: json['pricesPending'] == true,
      rough: [
        if (json['incompleteMonths'] case final List list)
          for (final month in list) (month as num).toInt(),
      ],
      missingRates: [
        if (json['missingRates'] case final List list)
          for (final currency in list) '$currency',
      ],
      unpricedStocks: jsonNumber(json['unpricedStocks'])?.toInt() ?? 0,
      dividends:
          income.children
              .where((line) => line.name == boardDividends)
              .firstOrNull
              ?.total ??
          0,
      income: income,
      expense: expense,
      asset: asset,
      debt: debt,
      net: net,
      saving: months((i) => _divide(net.values[i]!, income.values[i]!)),
      savingYear: _divide(net.total, income.total),
      worth: worth,
      growth: months((i) {
        if (i == 0) return null;
        final before = worth.values[i - 1]!;
        return _divide(worth.values[i]! - before, before);
      }),
    );
  }

  final int year;

  /// 最近一個月，1 月是 0。
  final int last;

  /// 今年有沒有任何紀錄。
  final bool recorded;

  /// 伺服器還在查月底的收盤價，過幾秒再讀就有。
  final bool pricesPending;

  /// 有股票沒有當月收盤價、用現在的股價代替的月份，1 月是 0。
  final List<int> rough;

  /// 本月沒有算進總資產的：沒有匯率的幣別、沒有股價的檔數。
  final List<String> missingRates;
  final int unpricedStocks;

  /// 收入裡的現金股利。伺服器把它單獨列一列；報表和首頁的收入沒有算。
  final num dividends;
  final BoardLine income, expense, asset, debt;

  /// 結餘＝收入−支出。
  final BoardLine net;

  /// 儲蓄率＝結餘÷收入。沒有收入的月份是 null。
  final List<num?> saving;
  final num? savingYear;

  /// 總資產＝資產−負債，和首頁、帳戶頁的總資產完全相同。
  final BoardLine worth;

  /// 總資產比前一個月多或少的比例。
  final List<num?> growth;
}

/// 連在一起的月份寫成一段，例如「1～3、6 月」。[months] 由小到大，1 月是 0。
String monthList(List<int> months) {
  final runs = <(int, int)>[];
  for (final month in months) {
    if (runs.isNotEmpty && runs.last.$2 == month) {
      runs.last = (runs.last.$1, month + 1);
    } else {
      runs.add((month + 1, month + 1));
    }
  }
  final text = [
    for (final (from, to) in runs)
      from == to ? '$from' : '$from${to - from > 1 ? '～' : '、'}$to',
  ].join('、');
  return '$text 月';
}

/// `52%`、`−12%`，算不出來是「—」。
String ratioText(num? ratio) {
  if (ratio == null) return '—';
  final percent = jsRound(ratio * 100);
  final digits = '${percent.abs()}'.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => ',',
  );
  return '${percent < 0 ? '−' : ''}$digits%';
}
