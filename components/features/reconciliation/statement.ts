import { hasExtra, splitRecords, uniqueNames, widthOf } from '@/lib/csvRows';
import type { ReconciliationCsvProfile, ReconciliationDateFormat } from '@/types/api';

/** 一列的每一格。broken 是引號沒有關好，後面幾列可能被併進來了。 */
export type Cells = string[] & { broken?: boolean };
/** 銀行明細的一格一格。規則和伺服器的 parseDelimited 相同，空白列不算，列數才會對得上。 */
export const splitRows = (text: string, delimiter: string): Cells[] => splitRecords(text, delimiter).map(({ cells, broken }) => (broken ? Object.assign(cells, { broken }) : cells));

export interface Columns { date: string; amount: string; debit: string; credit: string; description: string; fitid: string }
export interface Settings {
  delimiter: string; skipRows: number; hasHeader: boolean;
  dateFormat: ReconciliationDateFormat; amountSign: 'signed' | 'credit_card'; columns: Columns;
}
const NO_COLUMNS: Columns = { date: '', amount: '', debit: '', credit: '', description: '', fitid: '' };
export const DELIMITERS = [',', ';', '\t'];

/** 沒有名字的欄用 #1、#2 當名字，和伺服器相同，畫面上寫成「第 1 欄」。 */
export const columnName = (index: number) => `#${index + 1}`;
export function headersOf(rows: readonly string[][], { skipRows, hasHeader }: Pick<Settings, 'skipRows' | 'hasHeader'>): string[] {
  const body = rows.slice(skipRows);
  if (hasHeader) return body.length ? uniqueNames(body[0], widthOf(body[0], body.slice(1))) : [];
  return Array.from({ length: Math.max(0, ...body.slice(0, 50).map((row) => row.length)) }, (_, index) => columnName(index));
}

const DATES: [ReconciliationDateFormat, RegExp, [number, number, number]][] = [
  ['YYYY-MM-DD', /^(\d{4})-(\d{1,2})-(\d{1,2})$/, [1, 2, 3]],
  ['YYYY/MM/DD', /^(\d{4})\/(\d{1,2})\/(\d{1,2})$/, [1, 2, 3]],
  ['YYYYMMDD', /^(\d{4})(\d{2})(\d{2})$/, [1, 2, 3]],
  ['YYYY年MM月DD日', /^(\d{4})年(\d{1,2})月(\d{1,2})日$/, [1, 2, 3]],
  ['MM/DD/YYYY', /^(\d{1,2})\/(\d{1,2})\/(\d{4})$/, [3, 1, 2]],
  ['DD/MM/YYYY', /^(\d{1,2})\/(\d{1,2})\/(\d{4})$/, [3, 2, 1]],
  ['DD-MM-YYYY', /^(\d{1,2})-(\d{1,2})-(\d{4})$/, [3, 2, 1]],
];
function iso(year: number, month: number, day: number): string {
  const date = new Date(Date.UTC(year, month - 1, day));
  return year >= 100 && date.getUTCMonth() === month - 1 && date.getUTCDate() === day ? date.toISOString().slice(0, 10) : '';
}
/** 伺服器自己讀得懂的日期。 */
function plainDate(text: string, format: ReconciliationDateFormat): string {
  for (const [name, pattern, order] of DATES) {
    if (format !== 'auto' && format !== name) continue;
    const found = text.match(pattern);
    const date = found && iso(...(order.map((at) => Number(found[at])) as [number, number, number]));
    if (date) return date;
  }
  return '';
}
/** 日期，看不懂時是空字串。自動判定時多認得民國年（115/12/24、1151224）、點分隔和後面帶時間的寫法。 */
export function readDate(raw: string, format: ReconciliationDateFormat): string {
  const text = raw.trim();
  const plain = plainDate(text, format);
  if (plain || format !== 'auto') return plain;
  const short = text.replace(/[ T]+\d{1,2}:\d{2}(:\d{2})?(\.\d+)?$/, '').replace(/^(\d{2,4})\.(\d{1,2})\.(\d{1,2})$/, '$1/$2/$3');
  const roc = short.match(/^(?:民國)?(\d{2,3})[/\-年](\d{1,2})[/\-月](\d{1,2})日?$/) ?? short.match(/^(1\d{2})(\d{2})(\d{2})$/);
  if (roc && Number(roc[1]) >= 60 && Number(roc[1]) <= 199) return iso(Number(roc[1]) + 1911, Number(roc[2]), Number(roc[3]));
  return plainDate(short, 'auto');
}

/** 金額，看不懂或是 0 時是 null。(120) 是負數，千分位和幣號可以有。 */
export function readAmount(raw: string): number | null {
  const text = raw.trim().replace(/^'(?=[=+\-@])/, '').replace(/^\((.*)\)$/, '-$1').replace(/\s/g, '').replace(/^([+-]?)[$€£¥₩]/, '$1').replace(/,/g, '');
  return /^[+-]?(\d+\.?\d*|\.\d+)$/.test(text) && Number(text) !== 0 ? Number(text) : null;
}

export interface StatementRow {
  /** 檔案裡的第幾列，空白列不算。和伺服器說的列數相同。 */
  line: number;
  date: string;
  /** 正的是進來的錢，負的是出去的。 */
  amount: number;
  description: string;
  problem?: 'quote' | 'date' | 'amount' | 'extra';
  raw: string;
}

/** 照設定讀出每一列，規則和伺服器相同。 */
export function readStatement(rows: readonly Cells[], settings: Settings): StatementRow[] {
  const headers = headersOf(rows, settings);
  const { columns, amountSign, dateFormat } = settings;
  const at = (name: string) => (name ? headers.indexOf(name) : -1);
  const place = { date: at(columns.date), amount: at(columns.amount), debit: at(columns.debit), credit: at(columns.credit), description: at(columns.description) };
  const start = settings.skipRows + (settings.hasHeader ? 1 : 0);
  return rows.slice(start).map((cells, index) => {
    const pick = (column: number) => cells[column] ?? '';
    const date = readDate(pick(place.date), dateFormat);
    let signed: number | null;
    if (columns.amount) {
      signed = readAmount(pick(place.amount));
      if (signed !== null && amountSign === 'credit_card') signed = -signed;
    } else {
      const debit = readAmount(pick(place.debit));
      const credit = readAmount(pick(place.credit));
      signed = debit !== null ? -Math.abs(debit) : credit !== null ? Math.abs(credit) : null;
      if (signed !== null && amountSign === 'credit_card') signed = -signed;
    }
    return { line: start + index + 1, date, amount: signed ?? 0, description: pick(place.description), problem: cells.broken ? 'quote' as const : !date ? 'date' as const : signed === null ? 'amount' as const : settings.hasHeader && hasExtra(cells, headers.length) ? 'extra' as const : undefined, raw: cells.filter(Boolean).join('　') };
  });
}

const find = (headers: readonly string[], ...patterns: RegExp[]) => {
  for (const pattern of patterns) { const found = headers.find((header) => pattern.test(header)); if (found) return found; }
  return '';
};
function guessColumns(headers: readonly string[]): Columns {
  const date = find(headers, /^(交易|消費|記帳)日期?$/, /^日期$/, /日期|消費日|交易日|帳務日/, /date/i);
  const debit = find(headers, /^(支出|提出|借方|提款|支取)/, /支出|提出|借方|提款|支取|withdraw|debit/i);
  const credit = find(headers, /^(存入|貸方|收入|存款)/, /存入|貸方|收入|存款|deposit|credit/i);
  const split = debit && credit && debit !== credit;
  return {
    date,
    amount: split ? '' : find(headers.filter((header) => !/餘額|外幣|原幣|balance/i.test(header)), /^(新?[台臺]幣)?金額$/, /[台臺]幣.*金額/, /金額|amount/i),
    debit: split ? debit : '', credit: split ? credit : '',
    description: find(headers, /^(摘要|說明|消費明細|交易說明|交易摘要)$/, /摘要|說明|明細|商店|特店|description|memo|payee/i, /備註|note/i),
    fitid: find(headers, /^(fitid|交易識別碼)$/i),
  };
}
export const hasAmount = ({ amount, debit, credit }: Columns) => !!(amount || debit || credit);

/** 看內容猜格式：分隔符號、標題在第幾列、哪一欄是什麼。猜不到的欄位留空，請人自己選。 */
export function guessSettings(text: string, card = false): Settings {
  const seen = DELIMITERS.map((delimiter) => ({ delimiter, rows: splitRows(text.slice(0, 40_000), delimiter).slice(0, 60) }));
  const width = (rows: string[][]) => rows.reduce((sum, row) => sum + row.length - 1, 0);
  const { delimiter, rows } = seen.reduce((best, one) => (width(one.rows) > width(best.rows) ? one : best));
  const base = { delimiter, dateFormat: 'auto' as const };
  // 銀行常在標題前面放戶名、帳號、查詢期間。
  const header = rows.slice(0, 30).findIndex((row) => { const columns = guessColumns(row); return columns.date && hasAmount(columns) && !row.some((cell) => readDate(cell, 'auto')); });
  if (header >= 0) {
    const columns = guessColumns(rows[header]);
    const settings: Settings = { ...base, skipRows: header, hasHeader: true, amountSign: 'signed', columns };
    if (columns.amount) {
      const amounts = readStatement(rows, settings).filter((row) => !row.problem).map((row) => row.amount);
      const charges = amounts.length > 0 && amounts.filter((amount) => amount > 0).length >= amounts.length / 2;
      if (charges && (card || /消費/.test(columns.date + columns.description + columns.amount))) settings.amountSign = 'credit_card';
    }
    return settings;
  }
  // 沒有標題列：第一個有日期的那一列就是資料。
  const first = rows.findIndex((row) => row.some((cell) => readDate(cell, 'auto')));
  if (first < 0) return { ...base, skipRows: 0, hasHeader: true, amountSign: 'signed', columns: NO_COLUMNS };
  // 前一列欄數相同、沒有日期，那是沒見過的標題寫法。
  const titled = first > 0 && rows[first - 1].length === rows[first].length && rows[first - 1].filter(Boolean).length > 1;
  const settings: Settings = { ...base, skipRows: titled ? first - 1 : first, hasHeader: titled, amountSign: 'signed', columns: NO_COLUMNS };
  const headers = headersOf(rows, settings);
  const cells = rows[first];
  const dateAt = cells.findIndex((cell) => readDate(cell, 'auto'));
  const texts = cells.map((cell, index) => ({ cell, index })).filter(({ cell, index }) => index !== dateAt && cell && readAmount(cell) === null && !readDate(cell, 'auto'));
  return { ...settings, columns: { ...NO_COLUMNS, date: headers[dateAt] ?? '', description: headers[texts[0]?.index] ?? '' } };
}

export type SettingsIssue = 'missingDate' | 'missingAmount' | 'conflictingAmount' | 'missingColumn';
/** 送出以前先檢查，和伺服器的規則相同。missingColumn 是檔案裡沒有這一欄。 */
export function checkSettings(settings: Settings, headers: readonly string[]): { issue: SettingsIssue; column?: string } | null {
  const { columns } = settings;
  if (!columns.date) return { issue: 'missingDate' };
  if (columns.amount && (columns.debit || columns.credit)) return { issue: 'conflictingAmount' };
  if (!hasAmount(columns)) return { issue: 'missingAmount' };
  const lost = Object.values(columns).find((name) => name && !headers.includes(name));
  return lost ? { issue: 'missingColumn', column: lost } : null;
}

export function toProfile({ columns, ...settings }: Settings): ReconciliationCsvProfile {
  const { date, ...rest } = columns;
  return { ...settings, columns: { date, ...Object.fromEntries(Object.entries(rest).filter(([, name]) => name)) } };
}
export function fromProfile(profile: ReconciliationCsvProfile): Settings {
  const { delimiter, hasHeader, skipRows, dateFormat, amountSign, columns } = profile;
  const text = (name?: string) => name ?? '';
  return {
    delimiter: delimiter || ',', hasHeader: hasHeader !== false, skipRows: skipRows || 0, dateFormat: dateFormat || 'auto', amountSign: amountSign || 'signed',
    columns: { date: text(columns.date), amount: text(columns.amount), debit: text(columns.debit), credit: text(columns.credit), description: text(columns.description), fitid: text(columns.fitid) },
  };
}

/** 標題前面最多找幾列。 */
export const MAX_SKIP = 50;
/** 套用存好的格式。前面的說明有幾列每次不一定一樣，所以重新找一次標題或第一筆在哪裡。 */
export function fitProfile(profile: ReconciliationCsvProfile, text: string): Settings {
  const settings = fromProfile(profile);
  const rows = splitRows(text, settings.delimiter).slice(0, MAX_SKIP + 1);
  if (settings.hasHeader) {
    const names = Object.values(settings.columns).filter(Boolean);
    const at = rows.findIndex((row) => names.every((name) => row.includes(name)));
    return at < 0 ? settings : { ...settings, skipRows: at };
  }
  const first = readStatement(rows, { ...settings, skipRows: 0 }).findIndex((row) => !row.problem);
  if (first < 0) return settings;
  // 多出來的列和資料一樣寬時，可能是看不懂的交易，留著讓人看到，不能當成說明列略過。
  let at = first;
  while (at > settings.skipRows && rows[at - 1].length === rows[first].length) at -= 1;
  return { ...settings, skipRows: at };
}
/** 存好的格式裡最近用過、而且這個檔案每一欄都對得上的那一個。那是人確認過的，比猜的優先。 */
export function knownProfile<T extends { profile: ReconciliationCsvProfile | null; updatedAt: number }>(saved: readonly T[], text: string): T | undefined {
  const titled = guessSettings(text).hasHeader;
  return [...saved].sort((a, b) => b.updatedAt - a.updatedAt).find(({ profile }) => {
    // 沒有欄名的格式只看第幾欄，什麼檔案都對得上，所以只用在也沒有標題列的檔案。
    if (!profile || (profile.hasHeader === false && titled)) return false;
    const settings = fitProfile(profile, text);
    const rows = splitRows(text, settings.delimiter);
    return !checkSettings(settings, headersOf(rows, settings)) && readStatement(rows, settings).some((row) => !row.problem);
  });
}

export interface Prepared { content: string; profile: ReconciliationCsvProfile; /** 伺服器說的第幾列 → 檔案裡的第幾列。空的表示一樣。 */ lines: number[] }
const quote = (cell: string) => `"${cell.replace(/"/g, '""')}"`;
/**
 * 送給伺服器的內容。伺服器讀得懂時原封不動；民國年或要略過看不懂的列時，才整理成它讀得懂的樣子。
 */
export function prepare(text: string, rows: readonly string[][], settings: Settings, read: readonly StatementRow[]): Prepared {
  const headers = headersOf(rows, settings);
  const dateAt = headers.indexOf(settings.columns.date);
  const start = settings.skipRows + (settings.hasHeader ? 1 : 0);
  const kept = read.filter((row) => !row.problem);
  const odd = kept.some((row) => !plainDate((rows[row.line - 1][dateAt] ?? '').trim(), settings.dateFormat));
  // 有標題列的檔案，選了沒有名字或同名的那一欄時，伺服器的原始標題裡找不到，要整理過再送。
  const named = !settings.hasHeader || Object.values(settings.columns).every((name) => !name || rows[settings.skipRows]?.includes(name));
  if (named && !odd && kept.length === read.length) return { content: text, profile: toProfile(settings), lines: [] };
  const body = kept.map((row) => rows[row.line - 1].map((cell, index) => quote(index === dateAt ? row.date : cell)).join(','));
  // 前面補上空的列，列數才會和原本的檔案一樣。
  const before = Math.max(0, start - 1);
  const content = [...Array.from({ length: before }, () => '"-"'), headers.map(quote).join(','), ...body].join('\n');
  const lines = kept.map((row) => row.line);
  const same = lines.every((line, index) => line === before + 2 + index);
  return { content, profile: toProfile({ ...settings, delimiter: ',', skipRows: before, hasHeader: true, dateFormat: 'auto' }), lines: same ? [] : [...Array.from({ length: before + 1 }, () => 0), ...lines] };
}
/** 伺服器說的第幾列，換成檔案裡的第幾列。 */
export const originalLine = (lines: readonly number[], line: number) => lines[line - 1] || line;
