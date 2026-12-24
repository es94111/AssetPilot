// 比較與長測的統計方式。不需要伺服器：node --test server/testdata/benchmark/compare.test.mjs
import assert from 'node:assert/strict';
import test from 'node:test';
import { summarize, tables, verdict } from './compare-summary.mjs';
import { analyze, slope } from './soak-summary.mjs';

test('每一輪都同一邊較好且差一成以上才下結論', () => {
  assert.equal(verdict([100, 200, 90], [25, 50, 30]), 'Go 快 4.0 倍'); // 忙碌程度不同，輪內倍數仍一致
  assert.equal(verdict([25, 50, 30], [100, 200, 90]), 'Node 快 4.0 倍');
  assert.equal(verdict([100, 100, 100], [50, 50, 95]), '看不出差異');
  assert.equal(verdict([100, 100], [10, 10]), '輪數不足');
});

function legs() {
  const rows = [];
  for (const [kind, round, ms, rssKiB] of [['node', 1, 100, 300000], ['go', 1, 40, 40000], ['go', 2, 44, 41000], ['node', 2, 110, 310000], ['node', 3, 105, 305000], ['go', 3, 42, 40000]]) {
    rows.push({ event: 'start', kind, round, load: { busyPercent: 10 }, healthMs: ms, usableMs: ms, idle: { rssKiB, anonKiB: rssKiB } });
    rows.push({ event: 'latency', kind, round, name: 'dashboard', clients: 1, median: ms, p95: ms * 2 });
    rows.push({ event: 'during', kind, round, name: 'csv', ms: 900, idleMedian: ms, waitFirst: ms, waitMedian: ms, waitMax: ms, peakRssKiB: rssKiB });
    rows.push({ event: 'after', kind, round, memory: { rssKiB } });
  }
  return [...rows, { event: 'complete' }];
}

test('彙整每一輪並列出範圍，紀錄中斷或失敗時拒絕', () => {
  const summary = summarize(legs());
  assert.deepEqual(summary.latency[0].node, { mid: 105, low: 100, high: 110, rounds: 3 });
  assert.equal(summary.during.find((r) => r.metric === 'ms').verdict, '看不出差異');
  assert.match(tables(summary), /Go 快 2\.5 倍/);
  assert.match(tables(summary), /\| idleRssKiB→MiB \|.*\| Go 少 87% \|/);
  const old = legs().map((r) => r.kind === 'node' ? { ...r, kind: 'old' } : r);
  assert.match(tables(summarize([{ event: 'begin', pair: ['old', 'go'] }, ...old])), /修改前（毫秒）[^]*修改後 快 2\.5 倍/);
  assert.throws(() => summarize(legs().slice(0, -1)), /不完整/);
  assert.throws(() => summarize([{ event: 'failed' }, ...legs()]), /不完整/);
});

function soak(live, minutes = 120) {
  const sample = (minute) => ({ minute, memory: { rssKiB: 100000, anonKiB: 80000 }, group: { anonKiB: 90000, peakKiB: 200000, oomKills: 0 }, connections: 5,
    runtime: { live: live(minute) * 2 ** 20, goal: 2 ** 25, total: 2 ** 26, released: 2 ** 20, stacks: 2 ** 20, goroutines: 20 } });
  const rows = [{ event: 'begin', minutes }];
  for (let m = 0; m <= minutes; m++) rows.push({ event: 'busy', ...sample(m) }, ...(m < minutes ? [{ event: 'idle', ...sample(m) }] : []));
  return [...rows, { event: 'complete' }];
}

test('長測找得出緩慢上升，忽略持平與尖峰', () => {
  assert.equal(slope([[0, 1], [1, 2], [2, 50], [3, 4]]), 1);
  assert.deepEqual(analyze(soak(() => 10)).review, []);
  assert.deepEqual(analyze(soak((m) => (m % 10 === 0 ? 90 : 10))).review, []);
  assert.deepEqual(analyze(soak((m) => 10 + m / 50)).review, ['liveMiB']);
  assert.equal(analyze(soak(() => 10).slice(0, -1)).complete, false);
});
