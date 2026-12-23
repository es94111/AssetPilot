// Compare the semantic output of a fresh Node run with a reviewed baseline.
// The generated fixtures stay local. Only counts and checksums are versioned.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync, readdirSync } from 'node:fs';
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

// 早期的案例記在 reference.json，之後每個群組各有自己的 cases/<群組>.json，平行開發時不會改到同一個檔案。
const manifest = new URL('./reference.json', import.meta.url);
const casesDir = new URL('./cases/', import.meta.url);
const readManifest = (url) => JSON.parse(readFileSync(url, 'utf8'));
const groups = readdirSync(casesDir).filter((n) => n.endsWith('.mjs')).map((n) => n.slice(0, -4)).sort();
const groupManifest = (group) => new URL(group + '.json', casesDir);
const [first, second, only] = process.argv.slice(2);
const recording = first === '--record';

const owned = new Map(Object.keys(readManifest(manifest)).map((name) => [name, 'reference.json']));
for (const group of groups) {
  if (!existsSync(groupManifest(group))) {
    assert(recording, `缺少 cases/${group}.json，請執行 compare-golden.mjs --record testdata/golden ${group}`);
    continue;
  }
  for (const name of Object.keys(readManifest(groupManifest(group)))) {
    assert(!owned.has(name), `${name} 同時記在 ${owned.get(name)} 與 cases/${group}.json`);
    owned.set(name, group);
  }
}
if (recording && only) {
  assert(groups.includes(only), `沒有 cases/${only}.mjs`);
  // 還沒有人記錄的檔案就是這個群組新增的，已經不再產生的則移除。
  const produced = readdirSync(second).filter((n) => n.endsWith('.json')).map((n) => n.slice(0, -5));
  for (const name of produced) if (!owned.has(name)) owned.set(name, only);
  for (const [name, group] of owned) if (group === only && !produced.includes(name)) owned.delete(name);
}
const names = [...owned.keys()].sort();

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
        if (owned.get(name) === 'reference.json') return row;
        // cases-kit.mjs 約定：$ 開頭的欄位每次都不同，不列入摘要。
        return Object.fromEntries(Object.entries(row).filter(([key]) => !key.startsWith('$')));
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
const pick = (result, owner) => Object.fromEntries(Object.entries(result).filter(([name]) => owned.get(name) === owner));
const write = (url, value) => writeFileSync(url, JSON.stringify(value, null, 2) + '\n');
if (recording) {
  const result = summarize(second);
  if (only) write(groupManifest(only), pick(result, only));
  else {
    write(manifest, pick(result, 'reference.json'));
    for (const group of groups) write(groupManifest(group), pick(result, group));
  }
} else {
  const expected = Object.assign(readManifest(manifest), ...groups.map((group) => readManifest(groupManifest(group))));
  const sorted = Object.fromEntries(Object.entries(expected).sort(([a], [b]) => (a < b ? -1 : 1)));
  assert.deepEqual(summarize(first), sorted, 'reference drift');
  if (second) assert.deepEqual(summarize(second), sorted, 'regenerated reference drift');
  console.log(names.length + ' groups, ' + Object.values(sorted).reduce((n, v) => n + v.count, 0) + ' Node cases verified');
}
