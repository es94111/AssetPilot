// 由 internal/dashboard 的測試呼叫，在拋棄式測試庫用現行 Node 程式執行同一批報表、儀表板與資訊看板函式。
// 標準輸入是 { market: { 鍵: 回應文字 }, calls: [{ name, now, args }] }，最後一行輸出每個呼叫的結果。
import { readFileSync } from 'node:fs';
import { getDB, initDB } from '../../lib/db.ts';
import * as helpers from '../../lib/dashboardHelpers.ts';
import { getFullMoonInfoBoardData } from '../../lib/fullMoonInfoBoard.ts';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
const { market, calls } = JSON.parse(readFileSync(0, 'utf8'));
await initDB();
getDB().run('ANALYZE');

// 證交所與櫃買中心的替身，不連外網。鍵值與 node_test.go 的 marketKey 相同。
globalThis.fetch = async (input) => {
  const url = new URL(input);
  const q = url.searchParams;
  return new Response(market[`${url.hostname} ${q.get('stockNo') ?? q.get('stkno')} ${q.get('date') ?? q.get('d')}`] ?? '{}');
};
const RealDate = Date;
let clock = 0;
globalThis.Date = class extends RealDate {
  constructor(...args) { super(...(args.length ? args : [clock])); }
  static now() { return clock; }
};
console.error = () => {};
// 物件的鍵值順序也要相同。
const withOrder = (summary) => ({ ...summary, order: [summary.catMap, summary.dailyMap, summary.monthlyMap].map(Object.keys) });
const answers = [];
for (const { name, now, args } of calls) {
  clock = now;
  try {
    const answer = await (name === 'getFullMoonInfoBoardData' ? getFullMoonInfoBoardData : helpers[name])(...args);
    answers.push(name === 'getTransactionsSummary' ? withOrder(answer) : answer);
  } catch (e) {
    answers.push({ thrown: e.message });
  }
}
process.stdout.write('\n' + JSON.stringify(answers) + '\n', () => process.exit(0));
