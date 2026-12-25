import { readDate } from '../../reconciliation/statement';
import { MODULES, type FieldRule, type ModuleKey, type ModuleRule } from './modules';

export type Row = Record<string, string>;
/** 欄位 → 檔案的哪一欄。`=支出` 這種是每一列都填同一個值。 */
export type Mapping = Record<string, string>;
export const FIXED = '=';
/** 每三位一個逗號的寫法。 */
export const GROUPED = /^[+-]?\d{1,3}(?:,\d{3})+(?:\.\d*)?$/;

/** 伺服器同時看到中英文欄名時先讀英文的。 */
const inOrder = ({ names }: FieldRule) => [...names.slice(1), names[0]];
const exact = (field: FieldRule, headers: readonly string[]) => inOrder(field).find((name) => headers.includes(name)) ?? '';

/** 先找名稱一樣的，剩下的欄才用猜的，一欄只用一次。 */
export function guessMapping(module: ModuleRule, headers: readonly string[]): Mapping {
  const mapping: Mapping = {};
  for (const field of module.fields) mapping[field.key] = exact(field, headers);
  const used = new Set(Object.values(mapping).filter(Boolean));
  for (const field of module.fields) {
    if (mapping[field.key] || !field.like) continue;
    const found = headers.find((header) => header && !used.has(header) && field.like!.test(header));
    if (found) { mapping[field.key] = found; used.add(found); }
  }
  return mapping;
}

/** 這個檔案是哪一種資料。名稱完全符合的欄位越多越像，都不像時當成交易。 */
export function guessModule(headers: readonly string[]): ModuleKey {
  let best: { key: ModuleKey; score: number } = { key: 'transactions', score: 0 };
  for (const module of MODULES) {
    const needed = module.fields.filter((field) => field.required);
    const hit = needed.filter((field) => exact(field, headers)).length / needed.length;
    const score = hit * 10 + module.fields.filter((field) => exact(field, headers)).length;
    if (hit === 1 && score > best.score) best = { key: module.key, score };
  }
  return best.key;
}

export const missingFields = (module: ModuleRule, mapping: Mapping) => module.fields.filter((field) => field.required && !mapping[field.key]);

const KINDS: [string, RegExp][] = [['支出', /^(支出|expenses?|out|費用)$/i], ['收入', /^(收入|incomes?|in)$/i], ['轉出', /^(轉出|transfer[ _-]?out)$/i], ['轉入', /^(轉入|transfer[ _-]?in)$/i]];
const kindOf = (text: string) => KINDS.find(([, pattern]) => pattern.test(text.trim()))?.[0] ?? text;
/** 民國年換成西元，其他寫法交給伺服器判斷，不替人猜月份和日期的順序。 */
const dateOf = (text: string) => (/^\s*(民國\d{2,3}|1\d{2})[/\-.年]|^\s*1\d{6}\s*$/.test(text) && readDate(text, 'auto')) || text;

/**
 * 照對應整理成伺服器認得的欄位。檔案原本就用伺服器的欄名時內容不變，沒有對應到的欄位也照樣送出，
 * 自己匯出的檔案才還原得完整。
 */
export function mapRows(module: ModuleRule, rows: readonly Row[], mapping: Mapping): Row[] {
  const moves = module.fields.map((field) => ({ field, from: mapping[field.key] ?? '' })).filter(({ field, from }) => from !== exact(field, Object.keys(rows[0] ?? {})));
  const kind = module.key === 'transactions' ? module.fields.find((field) => field.key === 'type')! : null;
  const kindAt = kind && (kind.names.includes(mapping.type) ? mapping.type : kind.names[0]);
  const plain = module.fields.filter((field) => ['shares', 'price', 'fee', 'tax', 'cashDividend', 'stockDividend'].includes(field.key));
  return rows.map((row) => {
    const next: Row = { ...row };
    // 先清掉要換的欄位原本的內容，再填新的，兩欄對調時才不會互相蓋掉。
    for (const { field } of moves) for (const name of field.names) delete next[name];
    for (const { field, from } of moves) if (from) next[field.names[0]] = from.startsWith(FIXED) ? from.slice(1) : row[from] ?? '';
    if (kindAt && next[kindAt]) next[kindAt] = kindOf(next[kindAt]);
    // 股票的匯入不收千分位逗號，位置正確的才拿掉。
    for (const field of plain) for (const name of field.names) if (GROUPED.test(next[name] ?? '')) next[name] = next[name].replaceAll(',', '');
    for (const name of ['日期', 'date']) if (next[name]) next[name] = dateOf(next[name]);
    return next;
  });
}
/** 讀整理過的一列，找第一個有內容的欄名，順序和伺服器相同（英文的先）。 */
export function read(module: ModuleRule, row: Row, key: string): string {
  return inOrder(module.fields.find((field) => field.key === key)!).map((name) => row[name]).find(Boolean) ?? '';
}
