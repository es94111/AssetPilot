import assert from 'node:assert/strict';
import { ofxImports } from '../ofx-cases.mjs';

// Expectations are independent of parseOfx. Both stations could make the same mistake.
const accepted = {
  'bank-big5': { kind: 'bank', currency: 'USD', dates: ['2024-02-29', '2024-03-01'], total: 2 },
  'card-bom': { kind: 'credit_card', dates: ['2026-09-08', '2026-09-10'], total: 2,
    period: ['2026-09-01', '2026-09-30'] },
  broker: { kind: 'investment', dates: ['2026-09-11', '2026-09-15'], total: 5,
    skipped: { TRANSFER: 2, MARGININTEREST: 1, CLOSUREOPT: 1 } },
  mixed: { kind: 'credit_card', dates: ['2026-09-21', '2026-09-21'], total: 6 },
};
const rejected = {
  'bad-rows': '對帳檔中沒有可匯入的交易',
  'missing-statement': 'OFX 檔案中找不到帳戶對帳聲明（STMTRS／CCSTMTRS／INVSTMTRS）',
};

export function ofxRequests({ method, path, headers, body: { accountId, dateWindowDays } }) {
  return ofxImports().map(({ scenario, content }) => {
    const filename = scenario + '.ofx';
    const request = {
      method, path, headers, name: 'createReconciliationImport/ofx-' + scenario,
      body: { format: 'ofx', filename, content, accountId, dateWindowDays },
    };
    if (rejected[scenario]) {
      // Compare the entire error. Empty results omit failedAt, parser exceptions include it.
      const error = rejected[scenario];
      const response = scenario === 'bad-rows' ? { error } : { error, message: error, failedAt: 'parsing' };
      return { ...request, expectStatus: 400, expect: { '': response } };
    }
    const { kind, dates, period = ['', ''], currency = 'TWD', skipped = {}, total } = accepted[scenario];
    return {
      ...request, expectStatus: 200, save: { ['ofx-' + scenario]: '/sessionId' },
      expect: {
        '/sourceFormat': 'ofx', '/sourceKind': kind, '/filename': filename, '/currency': currency,
        '/dateFrom': dates[0], '/dateTo': dates[1], '/periodStart': period[0], '/periodEnd': period[1],
        '/skippedTypes': skipped, '/statementTotal': total, '/counts/statement_only': total,
        '/matchedCount': 0, '/ledgerTotal': 0,
      },
    };
  });
}

export async function verifyOFXImports(db) {
  const sessions = await db.query(`SELECT filename, source_kind, currency, statement_total::text, skipped_types
    FROM reconciliation_sessions WHERE source_format = 'ofx' ORDER BY filename COLLATE "C"`);
  assert.deepEqual(sessions.rows.map((s) => [
    s.filename, s.source_kind, s.currency, s.statement_total, JSON.parse(s.skipped_types),
  ]), Object.keys(accepted).sort().map((name) => {
    const { kind, total, currency = 'TWD', skipped = {} } = accepted[name];
    return [name + '.ofx', kind, currency, String(total), skipped];
  }));

  const items = await db.query(`SELECT s.filename, i.statement_line::text, i.date, i.direction,
      i.statement_amount::text, i.statement_description, i.kind
    FROM reconciliation_items i JOIN reconciliation_sessions s ON s.id = i.session_id
    WHERE s.source_format = 'ofx' ORDER BY s.filename COLLATE "C", i.statement_line`);
  assert.deepEqual(items.rows.map((r) => {
    assert.equal(r.kind, 'statement_only');
    return [r.filename, r.statement_line, r.date, r.direction, r.statement_amount, r.statement_description];
  }), [
    ['bank-big5.ofx', '1', '2024-02-29', 'debit', '1234.5', '中文'],
    ['bank-big5.ofx', '2', '2024-03-01', 'credit', '0.5', 'interest'],
    ['broker.ofx', '1', '2026-09-11', 'debit', '500', 'BUYSTOCK'],
    ['broker.ofx', '2', '2026-09-12', 'credit', '220', 'SELLSTOCK'],
    ['broker.ofx', '3', '2026-09-13', 'credit', '10', 'INCOME'],
    ['broker.ofx', '4', '2026-09-14', 'debit', '2', 'INVEXPENSE'],
    ['broker.ofx', '5', '2026-09-15', 'debit', '3', 'DEBIT'],
    ['card-bom.ofx', '1', '2026-09-08', 'debit', '880', '購物 — 餐飲'],
    ['card-bom.ofx', '2', '2026-09-10', 'credit', '120', '退款 & 折讓'],
    ...['credit', 'debit', 'credit', 'debit', 'credit', 'debit'].map((direction, i) =>
      ['mixed.ofx', String(i + 1), '2026-09-21', direction, i % 3 === 2 ? '0' : '1', '']),
  ]);

  const audit = await db.query(`SELECT result, metadata FROM data_operation_audit_log
    WHERE action = 'import_reconciliation' AND metadata::jsonb->>'filename' LIKE '%.ofx'
    ORDER BY (metadata::jsonb->>'filename') COLLATE "C"`);
  assert.deepEqual(audit.rows.map(({ result, metadata }) => {
    const data = JSON.parse(metadata);
    return [data.filename, result, data.failure_stage ?? data.imported];
  }), [
    ['bad-rows.ofx', 'failed', 'parsing'], ['bank-big5.ofx', 'success', 2],
    ['broker.ofx', 'success', 5], ['card-bom.ofx', 'success', 2],
    ['missing-statement.ofx', 'failed', 'parsing'], ['mixed.ofx', 'success', 6],
  ]);
}
