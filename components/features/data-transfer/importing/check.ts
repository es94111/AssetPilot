import { plain, type CsvFile } from '@/lib/csvRows';
import { GROUPED, read, type Row } from './mapping';
import type { ModuleRule } from './modules';
import type { ImportReply } from './send';

/** 帳上已經有的內容，用來估計哪些會略過。null 是還不知道。 */
export interface Known {
  accounts: readonly { id: string; name: string }[];
  categories: readonly { id: string; name: string; type: string; parentId?: string | null }[];
  transactions: readonly { date: string; type: string; amount: number | string; accountId?: string | null; categoryId?: string | null; note?: string | null; currency?: string | null }[] | null;
}
export type Problem = 'date' | 'amount' | 'type' | 'name' | 'symbol' | 'number' | 'day' | 'parent' | 'empty' | 'extra';
export interface Checked {
  fresh: number; skipped: number;
  /** row 是檔案的第幾列，標題是第 1 列。 */
  problems: { row: number; problem: Problem }[];
  /** 會自動建立的帳戶與分類。 */
  accounts: string[]; categories: string[];
}

/** 和伺服器相同：千分位要每三位一個逗號，不對時不猜。空白是 null。 */
export function readNumber(text: string): number | null {
  const value = text.trim();
  if (!value) return null;
  return value.includes(',') ? (GROUPED.test(value) ? Number(value.replaceAll(',', '')) : NaN) : Number(value);
}
export function validDate(text: string): string {
  const value = text.trim().replace(/^(\d{4})(\d{2})(\d{2})$/, '$1-$2-$3');
  const parts = value.match(/^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$/);
  if (!parts) return '';
  const date = `${parts[1]}-${parts[2].padStart(2, '0')}-${parts[3].padStart(2, '0')}`;
  return new Date(`${date}T00:00:00Z`).toString() !== 'Invalid Date' && new Date(`${date}T00:00:00Z`).toISOString().startsWith(date) ? date : '';
}
const TYPES: Record<string, string> = { 收入: 'income', 支出: 'expense', 轉出: 'transfer_out', 轉入: 'transfer_in' };

const categoryType = (text: string) => (text === '收入' || text === 'income' ? 'income' : text === '支出' || text === 'expense' ? 'expense' : '');
function transactionKey(date: string, type: string, amount: number, currency: string, account: string, category: string, note: string) {
  return JSON.stringify([date, type, Math.round(amount * 100), currency || 'TWD', account.trim(), type.startsWith('transfer') ? '' : category.trim(), note]);
}

/** 匯入以前先看一遍。規則和伺服器相同，但重複的只能估計，真正的筆數以匯入結果為準。 */
export function checkRows(module: ModuleRule, sent: readonly Row[], known: Known): Checked {
  const out: Checked = { fresh: 0, skipped: 0, problems: [], accounts: [], categories: [] };
  const accountNames = new Set(known.accounts.map(({ name }) => name.trim()));
  const names = new Map(known.categories.map(({ id, name }) => [id, name.trim()]));
  const newAccounts = new Set<string>();
  const newCategories = new Set<string>();
  const seen = new Map<string, number>();
  const addSeen = (key: string) => seen.set(key, (seen.get(key) ?? 0) + 1);
  const accountOf = new Map(known.accounts.map(({ id, name }) => [id, name.trim()]));
  if (module.key === 'transactions') for (const tx of known.transactions ?? []) addSeen(transactionKey(tx.date, tx.type, Number(tx.amount), tx.currency ?? 'TWD', accountOf.get(tx.accountId ?? '') ?? '', names.get(tx.categoryId ?? '') ?? '', tx.note ?? ''));
  if (module.key === 'categories') for (const { type, name, parentId } of known.categories) addSeen(JSON.stringify([type, names.get(parentId ?? '') ?? '', name.trim()]));
  const parents = new Set(module.key === 'categories' ? [
    ...known.categories.filter(({ parentId }) => !parentId || !names.has(parentId)).map(({ type, name }) => JSON.stringify([type, name.trim()])),
    ...sent.filter((row) => !read(module, row, 'parent').trim()).map((row) => JSON.stringify([categoryType(read(module, row, 'type')), read(module, row, 'name').trim()])),
  ] : []);

  sent.forEach((row, index) => {
    const at = (key: string) => read(module, row, key);
    const bad = (problem: Problem) => { out.problems.push({ row: index + 2, problem }); };
    if (module.key === 'transactions') {
      const date = validDate(at('date'));
      const amount = readNumber(at('amount'));
      const type = TYPES[at('type')];
      const others = ['originalAmount', 'twdAmount', 'fxFee', 'fxRate'].map((key) => readNumber(at(key)));
      if (!date) return bad('date');
      if (amount === null || !(amount > 0) || !Number.isFinite(amount)) return bad('amount');
      if (others.some((value) => value !== null && !(value >= 0)) || (others[1] && Math.abs(others[1] - amount) > 0.001)) return bad('number');
      if (!type) return bad('type');
      const account = at('account').trim();
      const category = at('category').trim();
      const leaf = category.split('>').at(-1)!.trim();
      const key = transactionKey(date, type, amount, at('currency').trim(), account, leaf, at('note'));
      const left = seen.get(key) ?? 0;
      if (left > 0) { seen.set(key, left - 1); out.skipped += 1; return undefined; }
      for (const name of [account, at('transferToAccount').trim()]) if (name && !accountNames.has(name)) newAccounts.add(name);
      if (leaf && !type.startsWith('transfer') && !known.categories.some((one) => one.type === type && one.name.trim() === leaf)) newCategories.add(category);
    } else if (module.key === 'accounts') {
      const name = at('name').trim();
      if (!name) return bad('name');
      if (accountNames.has(name)) { out.skipped += 1; return undefined; }
      const fee = readNumber(at('overseasFeeRate')) ?? 0;
      if (!Number.isFinite(readNumber(at('initialBalance')) ?? 0) || !(fee >= 0 && fee <= 100)) return bad('number');
      const day = at('statementClosingDay').trim();
      if (day && !(/^\d{1,2}$/.test(day) && Number(day) >= 1 && Number(day) <= 31)) return bad('day');
      accountNames.add(name);
    } else if (module.key === 'categories') {
      const type = categoryType(at('type'));
      const name = at('name').trim();
      const parent = at('parent').trim();
      if (!type) return bad('type');
      if (!name) return bad('name');
      if (parent && !parents.has(JSON.stringify([type, parent]))) return bad('parent');
      const key = JSON.stringify([type, parent, name]);
      if (seen.has(key)) { out.skipped += 1; return undefined; }
      addSeen(key);
    } else {
      if (!validDate(at('date'))) return bad('date');
      if (!at('symbol').trim()) return bad('symbol');
      const values = (module.key === 'stockTransactions' ? ['shares', 'price'] : ['cashDividend', 'stockDividend']).map((key) => readNumber(at(key)));
      if (values.some((value) => value !== null && !(value >= 0))) return bad('number');
      if (module.key === 'stockTransactions' && (!values[0] || values[1] === null)) return bad('number');
      if (module.key === 'stockDividends' && !values[0] && !values[1]) return bad('empty');
      if (module.key === 'stockTransactions' && !at('type').trim()) return bad('type');
    }
    out.fresh += 1;
    return undefined;
  });
  out.accounts = [...newAccounts];
  out.categories = [...newCategories];
  return out;
}

/** 試算表會把 = + - @ 開頭的內容當成公式，前面加上單引號，和匯出的檔案相同。負的數字不用。 */
function cell(value: string) {
  const text = /^'*[\t\r\n]*[=+\-@]/.test(value) && !/^-?[\d,.]+$/.test(value) ? `'${value}` : value;
  return /[",\r\n]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text;
}
/** 送得出去的列。欄位錯開的不送，錯開的內容會記到別的欄位去。fileRows 是送出的第幾筆在檔案的第幾列。 */
export function sendable({ rows, records, extra }: CsvFile): { rows: Row[]; fileRows: number[] } {
  const skip = new Set(extra);
  const kept = records.map(({ row }, index) => ({ row, index })).filter(({ row }) => !skip.has(row));
  return { rows: kept.map(({ index }) => rows[index]), fileRows: kept.map(({ row }) => row) };
}
/** 預覽的問題換成檔案的列號，再加上沒有送出的那幾列。 */
export function withFileRows(checked: Checked, fileRows: readonly number[], extra: readonly number[]): Checked {
  const problems = [...checked.problems.map(({ row, problem }) => ({ row: fileRows[row - 2] ?? row, problem })), ...extra.map((row) => ({ row, problem: 'extra' as const }))];
  return { ...checked, problems: problems.sort((a, b) => a.row - b.row) };
}
/** 伺服器的列號是送出的第幾筆加上標題，換成檔案的列號。沒有送出的那幾列也算錯誤，三個數字加起來才會等於檔案的筆數。 */
export function replyWithFileRows(reply: ImportReply, fileRows: readonly number[], extra: readonly number[], reason: string): ImportReply {
  const real = <T extends { row?: number }>(issues: T[]) => issues.map((issue) => ({ ...issue, row: issue.row && (fileRows[issue.row - 2] ?? issue.row) }));
  const errors = [...real(reply.errors), ...extra.map((row) => ({ row, reason }))].sort((a, b) => (a.row ?? 0) - (b.row ?? 0));
  return { ...reply, errors, warnings: real(reply.warnings), skipped: reply.skipped + extra.length };
}

/** 沒有匯入的那幾列，內容和原本的檔案一樣，最後多一欄原因。改好後可以直接再匯入。 */
export function failedCsv({ header, records }: Pick<CsvFile, 'header' | 'records'>, errors: readonly { row?: number; reason?: string }[], reasonHeader: string): string {
  const old = header.indexOf(reasonHeader);
  const keep = (cells: readonly string[]) => cells.filter((_, index) => index !== old).map(plain);
  const byRow = new Map(records.map((record) => [record.row, record.cells]));
  const lines = errors.filter(({ row }) => row && byRow.has(row)).map(({ row, reason }) => ({ cells: keep(byRow.get(row!)!), reason: reason ?? '' }));
  const width = lines.reduce((most, { cells }) => Math.max(most, cells.length), keep(header).length);
  const pad = (cells: string[], last: string) => [...cells, ...Array.from({ length: width - cells.length }, () => ''), last];
  return `\ufeff${[pad(keep(header), reasonHeader), ...lines.map(({ cells, reason }) => pad(cells, reason))].map((line) => `${line.map(cell).join(',')}\r\n`).join('')}`;
}
