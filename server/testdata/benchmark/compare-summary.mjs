// 彙整 compare.mjs 的紀錄：node compare-summary.mjs <core.jsonl> <heavy.jsonl> [--json]
//
// 每一輪先各自計算，再取各輪的中位數，並列出最好與最差的一輪。兩站的範圍有重疊時標示「看不出差異」，
// 不從單一個平均值下結論。
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { median } from './metrics.mjs';

export function spread(values) { return { mid: median(values), low: Math.min(...values), high: Math.max(...values), rounds: values.length }; }

// verdict 只有在兩站各輪的範圍完全分開時才說誰比較快。
export function verdict(node, go, memory = false) {
  if (memory && go.high < node.low) return `Go 少 ${Math.round(100 * (1 - go.mid / node.mid))}%`;
  if (memory && node.high < go.low) return `Node 少 ${Math.round(100 * (1 - node.mid / go.mid))}%`;
  if (go.high < node.low) return `Go 快 ${(node.mid / go.mid).toFixed(1)} 倍`;
  if (node.high < go.low) return `Node 快 ${(go.mid / node.mid).toFixed(1)} 倍`;
  return '看不出差異';
}

const pick = (rows, kind, test, value) => rows.filter((r) => r.kind === kind && test(r)).map(value);

export function summarize(rows) {
  const last = rows.at(-1);
  if (last?.event !== 'complete' || rows.some((r) => r.event === 'failed')) throw new Error('紀錄不完整或有失敗的輪次');
  const out = { old: rows[0].order?.includes('old') ?? false, latency: [], during: [], start: [], load: rows.filter((r) => r.load).map((r) => r.load.busyPercent) };
  const pair = [rows[0].order?.includes('old') ? 'old' : 'node', 'go']; // old 是修改前的 Go，放在 node 欄位
  const add = (list, label, test, value) => {
    const [node, go] = pair.map((kind) => pick(rows, kind, test, value));
    if (node.length && go.length) list.push({ ...label, node: spread(node), go: spread(go), verdict: verdict(spread(node), spread(go), label.metric.endsWith('KiB')) });
  };
  const names = (event) => [...new Set(rows.filter((r) => r.event === event).map((r) => r.name))];
  for (const name of names('latency')) for (const clients of [1, 20]) for (const metric of ['median', 'p95']) {
    add(out.latency, { name, clients, metric }, (r) => r.event === 'latency' && r.name === name && r.clients === clients, (r) => r[metric]);
  }
  for (const name of names('during')) for (const metric of ['ms', 'idleMedian', 'waitFirst', 'waitMedian', 'waitMax', 'peakRssKiB']) {
    add(out.during, { name, metric }, (r) => r.event === 'during' && r.name === name, (r) => r[metric]);
  }
  out.broken = Object.entries(Object.groupBy(rows.filter((r) => r.broken?.length), (r) => `${r.kind} ${r.name}`)).map(([key, list]) => [key, list.reduce((n, r) => n + r.broken.length, 0), list.length]);
  for (const [metric, value] of [['healthMs', (r) => r.healthMs], ['usableMs', (r) => r.usableMs], ['idleRssKiB', (r) => r.idle.rssKiB], ['idleAnonKiB', (r) => r.idle.anonKiB]]) {
    add(out.start, { metric }, (r) => r.event === 'start', value);
  }
  add(out.start, { metric: 'afterRssKiB' }, (r) => r.event === 'after', (r) => r.memory.rssKiB);
  return out;
}

const round = (n) => n >= 100 ? Math.round(n).toLocaleString('en-US') : n.toFixed(1);
const cell = (s, scale = 1) => `${round(s.mid / scale)}（${round(s.low / scale)}～${round(s.high / scale)}）`;

export function tables(summary) {
  const lines = [];
  const label = (text) => summary.old ? text.replace('Node', '修改前').replace('Go', '修改後') : text;
  const table = (head, rows) => lines.push('| ' + head.map(label).join(' | ') + ' |', '|' + ' --- |'.repeat(head.length), ...rows.map((r) => '| ' + [...r.slice(0, -1), label(r.at(-1))].join(' | ') + ' |'), '');
  if (summary.latency.length) table(['項目', '人數', '統計', 'Node（毫秒）', 'Go（毫秒）', '結果'],
    summary.latency.map((r) => [r.name, r.clients, r.metric, cell(r.node), cell(r.go), r.verdict]));
  if (summary.during.length) table(['操作', '指標', 'Node', 'Go', '結果'], summary.during.map((r) => {
    const scale = r.metric.endsWith('KiB') ? 1024 : 1;
    return [r.name, r.metric + (scale > 1 ? '→MiB' : ''), cell(r.node, scale), cell(r.go, scale), r.verdict];
  }));
  table(['啟動與記憶體', 'Node', 'Go', '結果'], summary.start.map((r) => {
    const scale = r.metric.endsWith('KiB') ? 1024 : 1;
    return [r.metric + (scale > 1 ? '→MiB' : ''), cell(r.node, scale), cell(r.go, scale), r.verdict];
  }));
  for (const [key, count, legs] of summary.broken) lines.push(`${key}：${legs} 輪中，其他人的儀表板共有 ${count} 次請求被斷線。`);
  const busy = spread(summary.load);
  lines.push(`量測前電腦的處理器忙碌程度：中位數 ${busy.mid}%，範圍 ${busy.low}～${busy.high}%。`);
  return lines.join('\n');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const json = process.argv.includes('--json');
  const all = process.argv.slice(2).filter((a) => !a.startsWith('--')).map((file) => summarize(readFileSync(file, 'utf8').trim().split('\n').map((l) => JSON.parse(l))));
  console.log(json ? JSON.stringify(all, null, 1) : all.map(tables).join('\n\n'));
}
