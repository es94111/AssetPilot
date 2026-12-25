import { isFutureMonthIndex } from '@/lib/fullMoonInfoBoardCutoff';
import type { BoardRow, FullMoonInfoBoardData } from '@/types/api';

/** 年度月表的計算。還沒到的月份一律是 null，畫面留白，不會被當成 0。不碰瀏覽器，直接用 node 測試。 */

export type Values = (number | null)[];
export interface Line {
  id: string;
  name: string;
  values: Values;
  /** 收支是全年合計；資產與負債是今年增減（最近一個月減一月）。 */
  total: number;
  /** 收支是占這一區的比例；資產與負債是今年增減的比例。算不出來是 null。 */
  ratio: number | null;
  children: Line[];
  /** 只有一個子分類時寫在名稱下面，不必展開。 */
  detail?: string;
}
export interface Section extends Line { kind: 'income' | 'expense' | 'asset' | 'debt' }
export interface Board {
  year: number;
  /** 最近一個月，1 月是 0。 */
  last: number;
  income: Section;
  expense: Section;
  asset: Section;
  debt: Section;
  /** 收入裡的現金股利。伺服器把它單獨列一列；報表和首頁的收入沒有算。 */
  dividends: number;
  /** 結餘＝收入−支出。 */
  net: Line;
  /** 儲蓄率＝結餘÷收入。沒有收入的月份是 null。 */
  saving: Values;
  savingYear: number | null;
  /** 總資產＝資產−負債，和首頁、帳戶頁的總資產完全相同。 */
  worth: Line;
  /** 總資產比前一個月多或少的比例。 */
  growth: Values;
  /** 有股票沒有當月收盤價、用現在的股價代替的月份，1 月是 0。 */
  rough: number[];
  /** 本月沒有算進總資產的：沒有匯率的幣別、沒有股價的檔數。 */
  missingRates: string[];
  unpricedStocks: number;
}

/** 伺服器（reports/infoboard_rows.go）給現金股利那一列的名稱。 */
const DIVIDENDS = '現金股利';
/** 伺服器給的帳戶種類，對應帳戶頁的說法（譯文鍵）。兩頁才會叫同一個名字。 */
export const KIND_NAMES: Record<string, string> = {
  銀行: 'features.accounts.typeLabels.bank', 現金: 'features.accounts.typeLabels.cash', 虛擬錢包: 'features.accounts.typeLabels.virtual_wallet',
  信用卡: 'features.accounts.typeLabels.credit_card', 帳戶: 'ui.board.otherAccounts', 投資: 'ui.home.netWorth.stocks',
};

const divide = (part: number, whole: number) => (whole > 0 ? part / whole : null);
const add = (rows: readonly Values[], last: number): Values => Array.from({ length: 12 }, (_, i) => (isFutureMonthIndex(i, last) ? null : rows.reduce((sum, row) => sum + (row[i] ?? 0), 0)));
const sum = (values: Values) => values.reduce<number>((total, value) => total + (value ?? 0), 0);

/** nameOf：資產與負債的分組名稱要怎麼寫。 */
export function buildBoard(data: FullMoonInfoBoardData, nameOf: (group: string) => string = (group) => group): Board {
  const last = data.visibleThroughMonthIndex;
  const flow = (id: string, name: string, values: Values, children: Line[] = []): Line => ({ id, name, values, total: sum(values), ratio: null, children });
  /** 餘額類：全年加總沒有意義，看今年多了還是少了。 */
  const stock = (id: string, name: string, values: Values, children: Line[] = []): Line => {
    const first = values[0] ?? 0, total = (values[last] ?? 0) - first;
    return { id, name, values, total, ratio: divide(total, first), children };
  };
  const section = (kind: Section['kind'], make: typeof flow): Section => {
    const rows = data.sections.find(({ tone }) => tone === kind)?.rows ?? [];
    // 沒有 group 的是父分類自己的紀錄，和它的子分類放在同一組。
    const groups = new Map<string, BoardRow[]>();
    for (const row of rows) groups.set(row.group || row.item, [...(groups.get(row.group || row.item) ?? []), row]);
    const lines = [...groups].map(([name, members]) => {
      const children = members.map((row) => make(`${kind}/${name}/${row.group ? row.item : ''}`, row.item, add([row.values], last)));
      const values = add(children.map((child) => child.values), last);
      const only = members.length === 1 ? members[0] : null;
      const line = make(`${kind}/${name}`, kind === 'asset' || kind === 'debt' ? nameOf(name) : name, values, only ? [] : children);
      return only?.group ? { ...line, detail: only.item } : line;
    });
    return { kind, ...make(kind, '', add(lines.map(({ values }) => values), last), lines) };
  };
  const share = (of: Section): Section => {
    const set = (line: Line): Line => ({ ...line, ratio: divide(line.total, of.total), children: line.children.map(set) });
    return { ...set(of), kind: of.kind };
  };
  const income = share(section('income', flow)), expense = share(section('expense', flow));
  const asset = section('asset', stock), debt = section('debt', stock);
  const minus = (a: Values, b: Values): Values => a.map((value, i) => (value === null ? null : value - (b[i] ?? 0)));
  const net = flow('net', '', minus(income.values, expense.values));
  const worth = stock('worth', '', minus(asset.values, debt.values));
  return {
    year: data.year, last, rough: data.incompleteMonths, missingRates: data.missingRates ?? [], unpricedStocks: data.unpricedStocks ?? 0, dividends: income.children.find(({ name }) => name === DIVIDENDS)?.total ?? 0, income, expense, asset, debt, net, worth,
    saving: net.values.map((value, i) => (value === null ? null : divide(value, income.values[i] ?? 0))),
    savingYear: divide(net.total, income.total),
    growth: worth.values.map((value, i) => { const before = i > 0 ? worth.values[i - 1] : null; return value === null || before === null ? null : divide(value - before, before); }),
  };
}

/** 連在一起的月份寫成一段，例如「1～3、6 月」。months 由小到大，1 月是 0。 */
export function monthList(months: readonly number[]): string {
  const runs: [number, number][] = [];
  for (const month of months) {
    const run = runs.at(-1);
    if (run?.[1] === month) run[1] += 1;
    else runs.push([month + 1, month + 1]);
  }
  return `${runs.map(([from, to]) => (from === to ? from : `${from}${to - from > 1 ? '～' : '、'}${to}`)).join('、')} 月`;
}

export const written = (ratio: number | null) => (ratio === null ? '—' : `${ratio < 0 && Math.round(ratio * 100) !== 0 ? '−' : ''}${Math.abs(Math.round(ratio * 100)).toLocaleString('zh-TW')}%`);
