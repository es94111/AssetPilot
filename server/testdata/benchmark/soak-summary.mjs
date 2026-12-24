// 彙整 soak-go.mjs 的紀錄：node soak-summary.mjs <soak.jsonl> [--json]
//
// 去掉第 0 分鐘，其餘平均分成六段取中位數。最後三段連續上升，或後半段的趨勢會讓一天多出一成以上，
// 都列為需要複查，不直接當成通過。結束碼：0 沒有上升、3 需要複查、1 紀錄不完整。
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { median } from './metrics.mjs';

const fields = {
  rssMiB: (r) => r.memory.rssKiB / 1024, anonMiB: (r) => r.memory.anonKiB / 1024, groupAnonMiB: (r) => r.group.anonKiB / 1024,
  liveMiB: (r) => r.runtime.live / 2 ** 20, goalMiB: (r) => r.runtime.goal / 2 ** 20, totalMinusReleasedMiB: (r) => (r.runtime.total - r.runtime.released) / 2 ** 20,
  stacksMiB: (r) => r.runtime.stacks / 2 ** 20, goroutines: (r) => r.runtime.goroutines, connections: (r) => r.connections,
};

// slope 是 Theil–Sen 斜率（每分鐘），取所有兩點連線斜率的中位數，不會被匯出時的尖峰帶偏。
export function slope(points) {
  const all = [];
  for (let i = 0; i < points.length; i++) for (let j = i + 1; j < points.length; j++) all.push((points[j][1] - points[i][1]) / (points[j][0] - points[i][0]));
  all.sort((a, b) => a - b);
  return all.length ? (all[(all.length - 1) >> 1] + all[all.length >> 1]) / 2 : 0;
}

export function analyze(rows) {
  const begin = rows.find((r) => r.event === 'begin');
  const complete = rows.at(-1)?.event === 'complete';
  const out = { minutes: begin?.minutes, complete, series: {}, review: [], errors: rows.flatMap((r) => (r.errors ?? []).map((e) => ({ minute: r.minute, error: e }))) };
  for (const event of ['idle', 'busy']) {
    const samples = rows.filter((r) => r.event === event && r.minute > 0);
    const size = Math.ceil(samples.length / 6);
    if (!complete || samples.length < begin.minutes - 1) out.complete = false;
    for (const [name, read] of Object.entries(fields)) {
      const windows = Array.from({ length: 6 }, (_, i) => samples.slice(i * size, (i + 1) * size)).filter((w) => w.length).map((w) => median(w.map(read)));
      const half = samples.slice(samples.length >> 1).map((r) => [r.minute, read(r)]);
      const perHour = slope(half) * 60;
      out.series[event + '.' + name] = { windows: windows.map((v) => Math.round(v * 10) / 10), perHour: Math.round(perHour * 100) / 100, max: Math.round(Math.max(...samples.map(read)) * 10) / 10 };
      const [a, b, c] = windows.slice(-3);
      if (event === 'idle' && (a < b && b < c || perHour * 24 > 0.1 * windows.at(-1))) out.review.push(name);
    }
  }
  out.oomKills = Math.max(...rows.filter((r) => r.group).map((r) => r.group.oomKills));
  out.peakGroupMiB = Math.round(Math.max(...rows.filter((r) => r.group).map((r) => r.group.peakKiB)) / 1024);
  return out;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const rows = readFileSync(process.argv[2], 'utf8').trim().split('\n').map((l) => JSON.parse(l));
  const result = analyze(rows);
  if (process.argv.includes('--json')) console.log(JSON.stringify(result, null, 1));
  else {
    console.log('| 指標 | 六段中位數 | 後半段每小時變化 | 最高 |\n| --- | --- | ---: | ---: |');
    for (const [name, s] of Object.entries(result.series)) console.log(`| ${name} | ${s.windows.join('、')} | ${s.perHour} | ${s.max} |`);
    console.log(JSON.stringify({ ...result, series: undefined }, null, 1));
  }
  process.exitCode = !result.complete ? 1 : result.review.length ? 3 : 0;
}
