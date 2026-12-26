// 配對、期別與搜尋，和網頁的 tests/lib/invoiceMatch.test.ts 用同一組數字。
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/invoices/invoice_match.dart';
import 'package:assetpilot/screens/invoices/invoice_models.dart';
import 'package:flutter_test/flutter_test.dart';

Invoice one([Map<String, dynamic> patch = const {}]) => Invoice.fromJson({
  'id': 'i',
  'invoiceNumber': 'AB12345678',
  'issueDate': '2026-12-24',
  'invoiceTotal': 185,
  'sellerName': '全聯實業股份有限公司',
  'bindingStatus': 'unlinked',
  ...patch,
});

Txn spent([Map<String, dynamic> patch = const {}]) => Txn.fromJson({
  'id': 'x',
  'date': '2026-12-24',
  'amount': 185,
  'type': 'expense',
  'currency': 'TWD',
  ...patch,
});

void main() {
  test('發票期別', () {
    expect(periodOf('2026-11-01'), '11512');
    expect(periodOf('2026-12-31'), '11512');
    expect(periodStart('11512'), '2026-11-01');
    expect(recentPeriods('2026-01-05', 3), ['11502', '11412', '11410']);
    expect(shiftDate('2026-01-01', -1), '2025-12-31');
    final groups = groupByPeriod([
      for (final date in ['2026-12-01', '2026-11-30', '2026-10-31'])
        one({'issueDate': date}),
    ]);
    expect(
      [for (final group in groups) (group.period, group.invoices.length)],
      [('11512', 2), ('11510', 1)],
    );
  });

  test('最像的候選排前面，並說得出理由', () {
    final found = findMatches(one(), [
      spent({'id': 'late', 'date': '2026-12-26'}),
      spent({'id': 'near', 'amount': 180}),
      spent({'id': 'same'}),
      spent({'id': 'shop', 'note': '全聯'}),
    ]);
    expect(
      [
        for (final match in found)
          (match.expense.id, match.tier, match.days, match.off, match.sameShop),
      ],
      [
        ('shop', MatchTier.exact, 0, 0, true),
        ('same', MatchTier.exact, 0, 0, false),
        ('late', MatchTier.days, 2, 0, false),
        ('near', MatchTier.amount, 0, -5, false),
      ],
    );
    expect(standsOut(found), isTrue);
  });

  test('兩筆一樣像時不替人決定', () {
    final twins = findMatches(one(), [
      spent({'id': 'a'}),
      spent({'id': 'b'}),
    ]);
    expect(twins.map((match) => match.expense.id), ['a', 'b']);
    expect(standsOut(twins), isFalse);
    expect(standsOut(const []), isFalse);
  });

  test('不能綁的支出不會列出來', () {
    expect(
      findMatches(one(), [
        spent({'type': 'income'}),
        spent({'currency': 'USD'}),
        spent({'isFxFee': true}),
        spent({
          'linkedInvoice': {
            'id': '1',
            'invoiceNumber': 'AB12345678',
            'sellerName': '店',
          },
        }),
        spent({'amount': 185.5}),
        spent({'date': '2027-01-15'}),
        spent({'date': '2026-12-10'}),
        spent({'amount': 400}),
      ]),
      isEmpty,
    );
  });

  test('搜尋店名、號碼與金額', () {
    final invoice = one({'invoiceTotal': 1280});
    for (final query in ['全聯', 'ab-1234', '1,280', '全聯 1280', ' ']) {
      expect(matchesSearch(invoice, query), isTrue, reason: query);
    }
    expect(matchesSearch(invoice, '全聯 999'), isFalse);
  });

  test('處理完一張接著看下一張', () {
    expect(nextAfter(['a', 'b', 'c'], 'b'), 'c');
    expect(nextAfter(['a', 'b', 'c'], 'c'), 'a');
    expect(nextAfter(['a'], 'a'), isNull);
  });
}
