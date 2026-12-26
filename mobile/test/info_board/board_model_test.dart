// 年度月表的計算，和網頁 tests/lib/fullMoonInfoBoard.test.ts 同一組數字。
import 'package:assetpilot/screens/info_board/board_model.dart';
import 'package:assetpilot/screens/info_board/board_rows.dart';
import 'package:assetpilot/screens/info_board/board_sheet.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'board_fixture.dart';

void main() {
  final board = Board.fromJson(webBoard());

  test('連在一起的月份寫成一段', () {
    expect(monthList([0]), '1 月');
    expect(monthList([0, 1]), '1、2 月');
    expect(monthList([0, 1, 2, 5, 9, 10]), '1～3、6、10、11 月');
    expect(board.rough, [0]);
  });

  test('還沒到的月份是 null，不會被畫成 0，也不影響合計', () {
    for (final line in [
      board.income,
      board.expense,
      board.asset,
      board.debt,
      board.net,
      board.worth,
    ]) {
      expect(line.values.skip(3), List<num?>.filled(9, null));
      expect(line.values.take(3), everyElement(isNotNull));
    }
    expect(board.growth[3], isNull);
    expect(board.saving[3], isNull);
  });

  test('收支看全年合計與占比，結餘和儲蓄率由它們算出來', () {
    expect(board.income.total, 2000);
    expect(board.dividends, 100);
    expect(board.expense.total, 1000);
    expect(board.net.values.take(3), [500, -100, 600]);
    expect(board.net.total, 1000);
    expect(board.saving.take(3), [.5, null, .6], reason: '沒有收入的月份算不出來');
    expect(board.savingYear, .5);
    expect(
      [
        for (final line in board.expense.children)
          (line.name, line.total, line.ratio),
      ],
      [('餐飲', 800, .8), ('投資', 200, .2)],
    );
    expect(board.expense.children[1].detail, '基金');
  });

  test('直接記在父分類的和子分類放在同一組', () {
    final food = board.expense.children.first;
    expect(
      [for (final child in food.children) (child.name, child.total)],
      [('午餐', 600), ('餐飲', 200)],
    );
    expect({for (final child in food.children) child.id}, hasLength(2));
  });

  test('資產、負債與總資產看今年增減，只算到最近一個月', () {
    expect(board.asset.total, 200);
    expect(board.debt.total, -200);
    expect(board.worth.values.take(3), [1200, 1800, 1600]);
    expect(board.worth.total, 400);
    expect(board.growth[0], isNull);
    expect(board.growth[1], .5);
  });

  test('百分比的寫法', () {
    expect(ratioText(.485), '49%');
    expect(ratioText(-.12), '−12%');
    expect(ratioText(-.001), '0%');
    expect(ratioText(null), '—');
    expect(ratioText(12.345), '1,235%');
  });

  test('對得到唯一的分類才能看交易，不用猜的', () {
    final table = flowTable(board);
    BoardRow find(String name) => table
        .visible(table.groups)
        .lastWhere((row) => row.name == name || row.detail == name);
    expect(boardCategory(find('午餐'), boardCategories), (
      id: 'lunch',
      exact: false,
    ));
    expect(boardCategory(find('餐飲'), boardCategories), (
      id: 'food',
      exact: true,
    ), reason: '直接記在父分類的只看那些');
    expect(
      boardCategory(
        table.rows.firstWhere((r) => r.name == '餐飲'),
        boardCategories,
      ),
      (id: 'food', exact: false),
    );
    expect(boardCategory(find('現金股利'), boardCategories), isNull);
    expect(
      boardCategory(find('午餐'), [
        ...boardCategories,
        {'id': 'x', 'name': '餐飲', 'type': 'expense', 'parentId': ''},
      ]),
      isNull,
      reason: '同名的有兩個',
    );
    const none = BoardRow(
      kind: BoardRowKind.group,
      id: 'a',
      name: '未分類',
      values: [],
      flow: BoardKind.expense,
      line: BoardLine(id: 'a', name: '未分類', values: [], total: 1),
    );
    expect(boardCategory(none, const [])?.id, txUncategorized);
  });
}
