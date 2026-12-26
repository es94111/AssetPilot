// 差額的算法，例子和網頁的 tests/lib/reconcileStatement.test.ts 相同。
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/reconciliation/gap.dart';
import 'package:flutter_test/flutter_test.dart';

DiffItem _item({
  String id = 'a',
  DiffKind kind = DiffKind.statementOnly,
  String date = '2026-12-10',
  bool income = false,
  num ledger = 0,
  num bank = 0,
}) => DiffItem(
  id: id,
  kind: kind,
  date: date,
  income: income,
  ledgerAmount: ledger,
  statementAmount: bank,
);

Txn _tx(num amount, String date, String account) =>
    Txn.fromJson({'amount': amount, 'date': date, 'accountId': account});

void main() {
  test('帳上比銀行多還是少，收入和支出的方向相反', () {
    // 銀行扣了、帳上沒扣：帳上比較多。
    expect(_item(bank: 320).effect, 320);
    expect(_item(bank: 320, income: true).effect, -320);
    expect(_item(kind: DiffKind.ledgerOnly, ledger: 50).effect, -50);
    expect(_item(kind: DiffKind.mismatch, ledger: 100, bank: 120).effect, 20);
  });

  test('補記的不再算進差額，標示沒問題的仍然算', () {
    final items = [
      _item(bank: .1),
      _item(id: 'b', bank: .2),
      _item(id: 'c', kind: DiffKind.ledgerOnly, ledger: .3),
    ];
    expect(summarize(items, {}).gap, 0, reason: '沒有小數誤差');
    expect(summarize(items, {'a': DiffMark.added, 'c': DiffMark.known}), (
      gap: -.1,
      known: 1,
      handled: 2,
      total: 3,
    ));
  });

  test('明細期間以外的帳上交易不算差異', () {
    final (:inside, :outside) = splitByPeriod(
      [
        _item(id: 'in', kind: DiffKind.ledgerOnly, date: '2026-12-31'),
        _item(id: 'out', kind: DiffKind.ledgerOnly, date: '2027-01-02'),
        _item(id: 'bank', date: '2027-01-02'),
      ],
      '2026-12-01',
      '2026-12-31',
    );
    expect(inside.map((item) => item.id), ['in', 'bank']);
    expect(outside.map((item) => item.id), ['out']);
  });

  test('只有一筆剛好等於差額時才指出來', () {
    final one = _item(id: 'one', bank: 320);
    final pair = [
      _item(id: 'x', bank: 40),
      _item(id: 'y', kind: DiffKind.ledgerOnly, ledger: 40),
    ];
    expect(culprit([one, ...pair], {}), 'one');
    expect(culprit([one], {}), isNull, reason: '只剩一筆，不必提示');
    expect(
      culprit([
        one,
        _item(id: 'two', bank: 320),
        _item(id: 'z', kind: DiffKind.ledgerOnly, ledger: 320),
      ], {}),
      isNull,
    );
  });

  test('去改過的交易，改對或刪掉就算處理好', () {
    final session = ReconcileSession.fromJson({
      'accountId': 'bank',
      'periodStart': '2026-12-01',
      'periodEnd': '2026-12-31',
    });
    const day = '2026-12-10';
    final wrong = _item(kind: DiffKind.mismatch, ledger: 240, bank: 320);
    expect(isFixed(wrong, _tx(320, day, 'bank'), session), isTrue);
    expect(isFixed(wrong, _tx(240, day, 'bank'), session), isFalse);
    // 刪掉以後，銀行那一筆還是沒有記。
    expect(isFixed(wrong, null, session), isFalse);
    final extra = _item(kind: DiffKind.ledgerOnly, ledger: 50);
    expect(isFixed(extra, null, session), isTrue);
    expect(isFixed(extra, _tx(50, day, 'cash'), session), isTrue);
    expect(isFixed(extra, _tx(50, '2027-01-02', 'bank'), session), isTrue);
    expect(isFixed(extra, _tx(50, day, 'bank'), session), isFalse);
  });

  test('日期由新到舊，同一天金額大的在前面', () {
    final items = inOrder([
      _item(id: 'old', date: '2026-12-01', bank: 900),
      _item(id: 'small', bank: 10),
      _item(id: 'big', bank: 50, income: true),
    ]);
    expect(items.map((item) => item.id), ['big', 'small', 'old']);
  });
}
