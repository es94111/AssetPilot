import assert from 'node:assert/strict';

// Guard the reviewed edge cases even when recording a new reference digest.
export function checkOFX(cases) {
  function sample(name) {
    const rows = cases.filter((r) => r.scenario === name);
    assert.equal(rows.length, 1, 'expected one OFX case for ' + name);
    return rows[0];
  }
  const bank = sample('bank-big5');
  assert.equal(bank.encoding, 'big5');
  const raw = Buffer.from(bank.bytes, 'base64');
  assert.ok(raw.includes(Buffer.from('a4a4a4e5', 'hex')));
  assert.equal(new TextDecoder('big5', { fatal: true }).decode(raw), bank.content);
  assert.equal(bank.out.version, 1);
  assert.equal(bank.out.currency, 'USD');
  assert.deepEqual(bank.out.kinds, ['bank']);
  assert.match(bank.content, /20240230/);
  assert.match(bank.content, /<TRNAMT>bad/);
  assert.deepEqual(bank.out.transactions.map((t) => [t.date, t.amount, t.direction, t.description]), [
    ['2024-02-29', 1234.5, 'debit', '中文'],
    ['2024-03-01', 0.5, 'credit', 'interest'],
  ]);

  const card = sample('card-bom');
  assert.equal(card.content.charCodeAt(0), 0xfeff);
  assert.match(card.content, /<ofx:CCSTMTRS>/);
  assert.equal(card.out.version, 2);
  assert.deepEqual(card.out.kinds, ['credit_card']);
  assert.deepEqual([card.out.periodStart, card.out.periodEnd], ['2026-09-01', '2026-09-30']);
  assert.deepEqual(card.out.transactions.map((t) => [t.fitid, t.amount, t.direction, t.description]), [
    ['card-1', 880, 'debit', '購物 — 餐飲'],
    ['card-2', 120, 'credit', '退款 & 折讓'],
  ]);

  const broker = sample('broker').out;
  assert.deepEqual(broker.kinds, ['investment']);
  assert.deepEqual(broker.skippedTypes, { TRANSFER: 2, MARGININTEREST: 1, CLOSUREOPT: 1 });
  assert.deepEqual(broker.transactions.map((t) => [t.typeCode, t.amount, t.direction, t.securityId, t.units]), [
    ['BUYSTOCK', 500, 'debit', 'A', 5],
    ['SELLSTOCK', 220, 'credit', 'A', 2],
    ['INCOME', 10, 'credit', '', 0],
    ['INVEXPENSE', 2, 'debit', '', 0],
    ['DEBIT', 3, 'debit', '', 0],
  ]);

  const mixed = sample('mixed');
  assert.equal(mixed.content.charCodeAt(0), 0xfeff);
  assert.deepEqual(mixed.out.kinds, ['bank', 'credit_card']);
  assert.deepEqual(mixed.out.accounts, ['bank-test', 'card-test']);
  assert.deepEqual(mixed.out.transactions.map((t) => [t.amount, t.direction]), [
    [1, 'credit'], [1, 'debit'], [0, 'credit'],
    [1, 'debit'], [1, 'credit'], [0, 'debit'],
  ]);
  assert.deepEqual(sample('bad-rows').out.transactions, []);
  const widths = sample('utf16-limits').out;
  assert.deepEqual(widths.accounts, ['文'.repeat(63)]);
  assert.deepEqual(widths.transactions.map((t) => [t.fitid, t.securityId, t.description]), [
    ['文'.repeat(127), '文'.repeat(63), '文'.repeat(499)],
  ]);
  assert.deepEqual(sample('extremes').out.transactions.map((t) => t.amount), [0.000001, 1e12]);
  const limit = sample('at-limit').out;
  assert.equal(limit.transactions.length, 20000);
  for (const [i, t] of limit.transactions.entries()) {
    assert.equal(t.amount, i + 1);
    assert.equal(t.direction, 'credit');
  }
  for (const [scenario, error] of [
    ['missing-statement', 'OFX 檔案中找不到帳戶對帳聲明（STMTRS／CCSTMTRS／INVSTMTRS）'],
    ['empty', 'OFX 檔案為空'],
    ['missing-root', '無法辨識 OFX 檔頭，請確認檔案為 OFX 1.x 或 2.x 格式'],
    ['over-limit', '單次最多匯入 20000 筆，請分批上傳'],
  ]) {
    const item = sample(scenario);
    assert.equal(item.error, error, scenario);
    assert.ok(!('out' in item), scenario);
  }
}
