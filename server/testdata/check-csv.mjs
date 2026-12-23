import assert from 'node:assert/strict';

// Also run before --record, so a new digest cannot silently lose IMP-01.
export function checkCSV(cases) {
  function sample(name) {
    const matching = cases.filter((item) => item.scenario === name);
    assert.equal(matching.length, 1, 'expected one CSV case for ' + name);
    return matching[0];
  }

  const batch = sample('bom-10000');
  assert.equal(batch.encoding, 'utf-8');
  assert.equal(Buffer.from(batch.bytes, 'base64').subarray(0, 3).toString('hex'), 'efbbbf');
  assert.deepEqual(batch.out.headers, ['日期', '金額', '摘要']);
  assert.deepEqual(batch.out.errors, []);
  assert.equal(batch.out.rows.length, 10000);
  for (const [i, row] of batch.out.rows.entries()) {
    assert.equal(row.line, i + 2);
    assert.equal(row.date, '2026-09-21');
    assert.equal(row.direction, i % 2 ? 'credit' : 'debit');
    assert.equal(row.amount, i + 1);
    assert.equal(row.description, '對帳,' + (i + 1));
  }
  const truncated = sample('short-last-row');
  assert.deepEqual(truncated.out.rows, batch.out.rows);
  assert.deepEqual(truncated.out.errors, [{ line: 10002, reason: '金額無法解析：（空白）' }]);

  const big5 = sample('big5');
  assert.equal(big5.encoding, 'big5');
  assert.ok(Buffer.from(big5.bytes, 'base64').includes(Buffer.from('a4a4a4e5', 'hex')));
  assert.deepEqual(big5.out.errors, []);
  assert.deepEqual(big5.out.rows.map((r) => [r.line, r.amount, r.direction, r.description]), [
    [2, 1234.5, 'debit', '中文'],
    [3, 0.5, 'credit', '中文'],
  ]);

  const limits = sample('utf16-limits').out;
  assert.deepEqual(limits.errors, []);
  assert.deepEqual(limits.rows.map((r) => [r.description, r.account, r.fitid]), [
    ['文'.repeat(499), '戶'.repeat(63), 'x'.repeat(127)],
    ['文'.repeat(101) + '😀', '戶'.repeat(62) + '😀', 'csv|2026-09-21|debit|1.00|' + '文'.repeat(101)],
  ]);

  const split = sample('split').out;
  assert.deepEqual(split.rows.map((r) => [r.line, r.direction, r.amount, r.description]), [
    [3, 'debit', 12, '餐飲'],
    [5, 'credit', 50, '退款'],
  ]);
  assert.deepEqual(split.errors, [{ line: 4, reason: '借方與貸方金額皆為空或無法解析' }]);

  for (const [name, reason] of [
    ['missing-columns', 'CSV 缺少對應欄位：金額、摘要（實際標題：日期）'],
    ['empty', 'CSV 檔案為空'],
    ['skip-all', '略過前導列後已無資料'],
    ['no-mapping', '缺少欄位對應設定（columns）'],
    ['no-date', '欄位對應缺少日期欄（columns.date）'],
    ['no-amount', '欄位對應缺少金額欄（columns.amount 或 columns.debit／credit）'],
    ['mixed-amount', '金額欄只能二選一：amount，或 debit／credit 分欄'],
    ['too-many', '單次最多匯入 20000 筆，請分批上傳'],
  ]) {
    const item = sample(name);
    assert.equal(item.error, reason, name);
    assert.ok(!('out' in item), name);
  }
}
