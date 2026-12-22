import assert from 'node:assert/strict';
import { decodeStatement, importStatements } from '../csv-cases.mjs';

export function withCSVImports(request) {
  const { headers, method, path } = request;
  const { accountId, dateWindowDays } = request.body;
  const extra = importStatements().map((sample) => {
    const { scenario, profile } = sample;
    const body = { format: 'csv', accountId, dateWindowDays, filename: scenario + '.csv',
      content: decodeStatement(sample), profile };
    const probe = { headers, method, path, name: 'createReconciliationImport/imp01-' + scenario, body };
    if (scenario === 'missing-columns') {
      return { ...probe, expectStatus: 400, expect: {
        '/failedAt': 'parsing', '/error': 'CSV 缺少對應欄位：金額、摘要（實際標題：日期）',
      } };
    }
    if (scenario === 'short-last-row') {
      return { ...probe, expectStatus: 400, expect: {
        '/error': 'CSV 有 1 列無法解析，已取消整批匯入',
        '/errors/0/line': 10002, '/errors/0/reason': '金額無法解析：（空白）',
      } };
    }
    assert.ok(scenario === 'bom-10000' || scenario === 'big5');
    const total = scenario === 'big5' ? 2 : 10000;
    return { ...probe, expectStatus: 200, save: { [scenario === 'big5' ? 'big5Session' : 'bulkSession']: '/sessionId' },
      expect: { '/filename': body.filename, '/statementTotal': total, '/ledgerTotal': 0,
        '/counts/statement_only': total, '/periodStart': '2026-09-21', '/periodEnd': '2026-09-21' } };
  });
  return [request, ...extra];
}

// Matching HTTP responses and identical snapshots could both hide dropped rows.
// Check each station against the synthetic source independently.
export async function verifyCSVImports(db) {
  const sessions = await db.query(`SELECT filename, statement_total::text FROM reconciliation_sessions
    WHERE source_format IS DISTINCT FROM 'ofx' ORDER BY filename`);
  assert.deepEqual(sessions.rows, [
    { filename: 'big5.csv', statement_total: '2' },
    { filename: 'bom-10000.csv', statement_total: '10000' },
    { filename: 'statement.csv', statement_total: '1' },
  ]);
  const { rows } = await db.query(
    `SELECT s.filename, i.statement_line::text, i.date, i.kind, i.direction, i.statement_amount::text, i.statement_description
     FROM reconciliation_items i JOIN reconciliation_sessions s ON s.id = i.session_id
     WHERE s.filename IN ('bom-10000.csv', 'big5.csv')
     ORDER BY s.filename, i.statement_line`,
  );
  assert.equal(rows.length, 10002);
  const big5Amounts = ['1234.5', '0.5'];
  for (const [index, row] of rows.entries()) {
    const big5 = index < big5Amounts.length;
    const n = index + 1 - (big5 ? 0 : big5Amounts.length);
    assert.equal(row.filename, big5 ? 'big5.csv' : 'bom-10000.csv');
    assert.equal(row.statement_line, String(n + 1));
    assert.equal(row.date, '2026-09-21');
    assert.equal(row.kind, 'statement_only');
    assert.equal(row.direction, n % 2 ? 'debit' : 'credit');
    assert.equal(row.statement_amount, big5 ? big5Amounts[index] : String(n));
    assert.equal(row.statement_description, big5 ? '中文' : '對帳,' + n);
  }
}
