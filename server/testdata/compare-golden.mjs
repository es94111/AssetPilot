// Compare the semantic output of a fresh Node run with a reviewed baseline.
// The generated fixtures stay local. Only counts and checksums are versioned.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { checkTWD } from './check-twd.mjs';
import { checkFIFO } from './check-fifo.mjs';
import { checkCSV } from './check-csv.mjs';
import { checkOFX } from './check-ofx.mjs';
import { checkUserTime } from './check-user-time.mjs';
import { checkInvoiceAllocations, checkRepayments } from './check-allocations.mjs';
import { checkAnnualPerformance } from './check-performance.mjs';
import { checkFeesAndTax } from './check-fees-tax.mjs';
import { checkReports } from './check-reports.mjs';
import { checkCollate } from './check-collate.mjs';

const manifest = new URL('./reference.json', import.meta.url);
const names = [
  'client-ip',
  'coerce',
  'duration',
  'fifo',
  'jwt',
  'numbers',
  'passkey',
  'recurring-dates',
  'text',
  'twd',
  'fees-tax',
  'performance',
  'repayment',
  'invoice-allocation',
  'savings-goal',
  'heatmap',
  'dashboard',
  'csv',
  'ofx',
  'user-time',
  'crypto',
  'passkey-register',
  'collate',
  'ledger',
  'audit',
  'time-zone',
  'calendar',
  'iso-time',
  'currency',
  'ledger-amount',
  'origin',
  'go-jobs',
  'sentry-config',
  'sentry-scrub',
].sort();

function summarize(dir) {
  const actual = readdirSync(dir)
    .filter((n) => n.endsWith('.json'))
    .sort();
  assert.deepEqual(actual, names.map((n) => n + '.json').sort(), 'reference file list changed');
  return Object.fromEntries(
    names.map((name) => {
      const data = JSON.parse(readFileSync(join(dir, name + '.json'), 'utf8'));
      assert(Array.isArray(data) && data.length >= 2000, name + ' needs at least 2000 cases');
      if (name === 'twd') checkTWD(data);
      if (name === 'fifo') checkFIFO(data);
      if (name === 'csv') checkCSV(data);
      if (name === 'ofx') checkOFX(data);
      if (name === 'user-time') checkUserTime(data);
      if (name === 'invoice-allocation') checkInvoiceAllocations(data);
      if (name === 'repayment') checkRepayments(data);
      if (name === 'performance') checkAnnualPerformance(data);
      if (name === 'fees-tax') checkFeesAndTax(data);
      if (['savings-goal', 'heatmap', 'dashboard'].includes(name)) checkReports(name, data);
      if (name === 'collate') checkCollate(data);
      const stable = data.map((row) => {
        if (name === 'jwt') return [row.name, row.ok];
        if (name === 'passkey')
          return [
            row.name,
            row.algorithm,
            row.stored,
            row.counter,
            row.ok,
            row.assertion.response.clientDataJSON,
            row.assertion.response.authenticatorData,
          ];
        if (name === 'passkey-register')
          return [row.id, row.mode, row.challenge, row.algorithm, row.out];
        if (name === 'crypto') return [row.kind, row.i, row.out];
        return row;
      });
      return [
        name,
        {
          count: data.length,
          sha256: createHash('sha256').update(JSON.stringify(stable)).digest('hex'),
        },
      ];
    }),
  );
}
const [first, second] = process.argv.slice(2);
if (first === '--record') {
  const result = summarize(second);
  writeFileSync(manifest, JSON.stringify(result, null, 2) + '\n');
} else {
  const expected = JSON.parse(readFileSync(manifest, 'utf8'));
  assert.deepEqual(summarize(first), expected, 'reference drift');
  if (second) assert.deepEqual(summarize(second), expected, 'regenerated reference drift');
  console.log(
    names.length +
      ' groups, ' +
      Object.values(expected).reduce((n, v) => n + v.count, 0) +
      ' Node cases verified',
  );
}
