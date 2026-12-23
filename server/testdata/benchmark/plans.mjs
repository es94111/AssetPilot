// Diagnostic only. SQL and parameters stay inside the isolated database worker.
import { createHash } from 'node:crypto';
import { once } from 'node:events';

const scans = new Map([['Seq Scan', 'seq'], ['Index Scan', 'index'],
  ['Index Only Scan', 'indexOnly'], ['Bitmap Heap Scan', 'bitmap']]);

export function transactionRead(message) {
  const sql = message.sql?.trim().replace(/;+$/, '');
  if (!sql || !/^(SELECT|WITH)\b/i.test(sql) ||
      !/\b(?:FROM|JOIN)\s+(?:"?public"?\s*\.\s*)?"?transactions\b/i.test(sql)) return null;
  // Select candidates from the application's own messages, not user-supplied SQL.
  // The extended protocol and READ ONLY transaction are enforced independently.
  if (/;|\b(?:INSERT|UPDATE|DELETE|MERGE|INTO)\b/i.test(sql) || !Array.isArray(message.params)) {
    throw new Error('Unexpected transaction statement');
  }
  return { sql, params: message.params };
}

const count = (value) => Number.isSafeInteger(value) && value >= 0;
const duration = (value) => Number.isFinite(value) && value >= 0 &&
  Number.isSafeInteger(Math.round(value * 1000)) && Math.round(value * 1000) / 1000 === value;
const scanKinds = new Set(scans.values());

function validate(row) {
  if (!row || Object.keys(row).length !== 8 || typeof row.id !== 'string' || !/^[a-f0-9]{64}$/.test(row.id) ||
      ![row.planningMs, row.executionMs].every(duration) ||
      ![row.sharedHits, row.sharedReads, row.tempReads, row.tempWrites].every(count) ||
      !Array.isArray(row.scans) || !row.scans.every((s) => s && Object.keys(s).length === 4 &&
        scanKinds.has(s.kind) && [s.rows, s.loops, s.removed].every(count))) {
    throw new Error('Invalid plan counters');
  }
  return row;
}

export function validatePlans(values) {
  if (!Array.isArray(values)) throw new Error('Missing plan observations');
  const plans = values.map(validate);
  if (!plans.some((p) => p.scans.some((s) => s.loops > 0))) throw new Error('Missing transaction scan');
  return plans;
}

export function planCounters(sql, plan) {
  const root = plan.Plan;
  const reads = [];
  function visit(node) {
    if (node['Relation Name'] === 'transactions') {
      reads.push({ kind: scans.get(node['Node Type']), rows: node['Actual Rows'],
        loops: node['Actual Loops'], removed: node['Rows Removed by Filter'] ?? 0 });
    }
    for (const child of node.Plans ?? []) visit(child);
  }
  visit(root);
  // Child buffer counts are already included in their parents.
  return validate({ id: createHash('sha256').update(sql).digest('hex'),
    planningMs: plan['Planning Time'], executionMs: plan['Execution Time'],
    sharedHits: root['Shared Hit Blocks'], sharedReads: root['Shared Read Blocks'],
    tempReads: root['Temp Read Blocks'], tempWrites: root['Temp Written Blocks'], scans: reads });
}

export async function explainReads(client, reads) {
  if (!reads.length) throw new Error('No transaction reads');
  await client.query('BEGIN READ ONLY');
  try {
    await client.query("SET LOCAL statement_timeout = '15s'");
    const results = [];
    for (const input of reads) {
      const query = transactionRead(input);
      if (!query) throw new Error('Not a transaction read');
      const result = await client.query({
        text: 'EXPLAIN (ANALYZE, BUFFERS, TIMING OFF, FORMAT JSON) ' + query.sql,
        values: query.params, queryMode: 'extended',
      });
      results.push(planCounters(query.sql, result.rows[0]['QUERY PLAN'][0]));
    }
    return results;
  } finally {
    await client.query('ROLLBACK');
  }
}

export async function diagnosePlans({ child, measure, report }) {
  async function exchange(command) {
    const reply = once(child, 'message', { signal: AbortSignal.timeout(30000) });
    child.send(command);
    return (await reply)[0];
  }
  for (const name of ['dashboard', 'transactions', 'reports']) {
    if ((await exchange('begin-plans'))?.type !== 'plans-ready') throw new Error('Plan probe not ready');
    await measure(name);
    const reply = await exchange('end-plans');
    if (reply?.type !== 'plans') throw new Error('Plan probe failed');
    report('plans', { name, plans: validatePlans(reply.plans) });
  }
}
