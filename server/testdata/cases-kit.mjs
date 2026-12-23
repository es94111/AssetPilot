// cases/<群組>.mjs 共用的工具，只能由 gen-cases.mjs 執行。
//
//	import { lib, save, series, int, pick, attempt } from '../cases-kit.mjs';
//	const { normalizeDate } = await lib('accountHelpers');
//	save('date-input', series(2500, (i) => { const text = ...; return { text, out: normalizeDate(text) }; }));
//
// 輸入要涵蓋一般值、邊界和看不懂的內容。答案一律呼叫現行 Node 函式取得，不要自己算。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const [repo, out] = process.argv.slice(2);

/** 匯入 lib/<name>.ts。 */
export const lib = (name) => import(pathToFileURL(path.join(repo, 'lib', name + '.ts')).href);
/** 讀取儲存庫裡的檔案。 */
export const file = (name) => fs.readFileSync(path.join(repo, name), 'utf8');

/**
 * 寫出一組標準答案，至少 2,000 筆。每筆是物件；名稱以 $ 開頭的欄位每次都不同
 * （例如隨機 IV 的密文），不列入摘要。名稱不能和其他群組重複。
 */
export function save(name, rows) {
  assert(rows.length >= 2000, name + ' needs at least 2000 cases');
  fs.writeFileSync(path.join(out, name + '.json'), JSON.stringify(rows));
  console.log(name, rows.length);
}

// 固定亂數種子，重跑會得到相同的案例。
let state = 20261223;
export const rnd = () => {
  state = (state + 0x6d2b79f5) | 0;
  let t = Math.imul(state ^ (state >>> 15), 1 | state);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
export const int = (a, b) => a + Math.floor(rnd() * (b - a + 1));
export const pick = (list) => list[int(0, list.length - 1)];
export const series = (n, fn) => Array.from({ length: n }, (_, i) => fn(i));
/** 所有清單的組合。 */
export const cross = (...lists) => lists.reduce((rows, list) => rows.flatMap((row) => list.map((v) => [...row, v])), [[]]);
/** 回傳 { out } 或 { error: 訊息 }，錯誤文字也要相同時使用。 */
export const attempt = (fn) => {
  try {
    return { out: fn() };
  } catch (e) {
    return { error: e instanceof Error ? e.message : String(e) };
  }
};
