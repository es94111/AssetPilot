import { queryAll } from './db';
import { listCategorySuggestionCandidates } from './smartAssist';
import { suggestCategories } from './smartCategorySuggestions';

const HISTORY_DAYS = 180;
const REQUIRED_INDEPENDENT_MATCHES = 3;
const BANK_NOTE = /^(.*?)｜信用卡末四碼 \d{4}(?:｜\d{2}:\d{2})?｜(?:中國信託消費通知|永豐銀行信用卡消費通知)$/;
const LEGACY_NOTICE_MARKER = /(?:^|\r?\n)\[中信通知 [0-9a-f]{64}\]\s*$/i;

export interface BankCategoryItem {
  key: string;
  merchant: string;
  date: string;
}

interface HistoryRow {
  note: string;
  category_id: string;
  date: string;
}

export interface BankCategorySuggestion {
  categoryId: string;
  categoryName: string;
  parentName: string | null;
  matchedCount: number;
}

export interface BankCategoryResult {
  key: string;
  autoCategoryId: string | null;
  suggestions: BankCategorySuggestion[];
}

function normalizeMerchant(merchant: string): string {
  return merchant.normalize('NFKC').trim().replace(/\s+/g, ' ').toLowerCase();
}

function hasMerchant(merchant: string): boolean {
  return Boolean(merchant) && !/^(?:商店未提供|商家未提供|未提供)$/.test(merchant);
}

function historyStart(date: string): string {
  const start = new Date(date + 'T00:00:00Z');
  start.setUTCDate(start.getUTCDate() - HISTORY_DAYS);
  return start.toISOString().slice(0, 10);
}

function readHistoryMerchant(note: string): { merchant: string; fromBankNotice: boolean } {
  const withoutMarker = note.trim().replace(LEGACY_NOTICE_MARKER, '').trim();
  const bankNote = BANK_NOTE.exec(withoutMarker);
  return {
    merchant: normalizeMerchant(bankNote?.[1] ?? withoutMarker),
    fromBankNotice: Boolean(bankNote) || withoutMarker !== note.trim(),
  };
}

function firstOnOrAfter(rows: { date: string }[], date: string): number {
  let left = 0;
  let right = rows.length;
  while (left < right) {
    const middle = Math.floor((left + right) / 2);
    if (rows[middle].date < date) left = middle + 1;
    else right = middle;
  }
  return left;
}

export function getBankBackfillCategorySuggestions(
  dataOwnerId: string,
  items: BankCategoryItem[],
): BankCategoryResult[] {
  const queries = items.map((item) => ({
    ...item,
    merchant: normalizeMerchant(item.merchant),
    start: historyStart(item.date),
  }));
  const dates = [...new Set(queries.filter((item) => hasMerchant(item.merchant)).map((item) => item.date))].sort();
  if (dates.length === 0) {
    return items.map(({ key }) => ({ key, autoCategoryId: null, suggestions: [] }));
  }

  const categories = listCategorySuggestionCandidates(dataOwnerId, 'expense');
  const byId = new Map(categories.map((category) => [category.id, category]));
  const windows: Array<{ start: string; end: string }> = [];
  for (const date of dates) {
    const start = historyStart(date);
    const previous = windows.at(-1);
    if (previous && start <= previous.end) previous.end = date;
    else windows.push({ start, end: date });
  }
  const dateFilter = windows.map(() => '(date >= ? AND date < ?)').join(' OR ');
  const history = (queryAll(
    `SELECT category_id, note, date FROM transactions
     WHERE user_id = ? AND type = 'expense' AND (${dateFilter})
       AND COALESCE(category_id, '') != '' AND COALESCE(note, '') != ''
       AND COALESCE(is_fx_fee, 0) = 0
     ORDER BY date`,
    [dataOwnerId, ...windows.flatMap(({ start, end }) => [start, end])],
  ) as unknown as HistoryRow[])
    .map((row) => ({ categoryId: row.category_id, date: row.date, ...readHistoryMerchant(row.note) }))
    .filter((row) => hasMerchant(row.merchant));

  return queries.map(({ key, merchant, date, start }) => {
    if (!hasMerchant(merchant)) return { key, autoCategoryId: null, suggestions: [] };

    const earlier = history.slice(firstOnOrAfter(history, start), firstOnOrAfter(history, date));
    const exact = earlier.filter((row) => row.merchant === merchant);
    const independent = exact.filter((row) => !row.fromBankNotice);
    const consensusId = independent[0]?.categoryId;
    const consensus = consensusId ? byId.get(consensusId) : undefined;
    if (consensus && independent.length >= REQUIRED_INDEPENDENT_MATCHES &&
        exact.every((row) => row.categoryId === consensus.id)) {
      return {
        key,
        autoCategoryId: consensus.id,
        suggestions: [{
          categoryId: consensus.id,
          categoryName: consensus.name,
          parentName: consensus.parentName,
          matchedCount: exact.length,
        }],
      };
    }

    const suggestions = suggestCategories({
      note: merchant,
      type: 'expense',
      history: earlier.map((row) => ({ categoryId: row.categoryId, date: row.date, note: row.merchant })),
      categories,
      today: date,
    }).map(({ categoryId, categoryName, parentName, matchedCount }) =>
      ({ categoryId, categoryName, parentName, matchedCount }));
    return { key, autoCategoryId: null, suggestions };
  });
}
