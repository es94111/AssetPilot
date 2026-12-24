// 智慧輔助：分類建議、固定收支偵測、銀行消費分類，以及固定收支在一段期間內的入帳日。
import { cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { suggestCategories, tokenizeNote } = await lib('smartCategorySuggestions');
const { detectRecurringPatterns, filterExistingRecurring, matchFrequency } = await lib('recurringDetection');
const { listRecurringDatesInWindow } = await lib('recurringSchedule');

const day = 86_400_000;
const addDays = (date, n) => new Date(Date.parse(date) + n * day).toISOString().slice(0, 10);
const daysApart = (a, b) => Math.round((Date.parse(b) - Date.parse(a)) / day);
const hex = (n) => series(n, () => pick([...'0123456789abcdef'])).join('');
const chance = (p) => rnd() < p;

// ── 詞彙 ──
const letters = [...'早餐店咖啡午蛋餅豆漿 aBc9Zz-_/,.!　커피구독カフェｶﾌｪＡ１é', '🌕', '𠮷', 'İ', 'ı', 'ſ', 'K', 'Σ', 'ß', '\n', '\u30fb', '\u4dbf', '\u4dc0', '\ud7af', '\u3400', '\u303f', '\u3040', '\u3100', '\u3130', '\u3190'];
save('smart-tokens', [
  '', '   ', '!!! ,,, ???', '早餐 Coffee Shop', '早餐早餐', 'a'.repeat(201), '早'.repeat(199) + '午餐', '早'.repeat(199) + '🌕午', 'x'.repeat(199) + '🌕y', 'İ'.repeat(150) + '早餐',
  ...series(2500, () => series(int(1, chance(0.05) ? 230 : 14), () => pick(letters)).join('')),
].map((note) => ({ note, out: tokenizeNote(note) })));

// ── 分類建議 ──
const notes = ['早餐', '早餐 蛋餅', '早餐 豆漿', '早餐店', '午餐', '午餐 便當', '咖啡', 'coffee', 'Coffee Shop', '早', '全家 早餐 咖啡', '커피 구독', 'uber', 'UBER eats', '加油', '!!!', 'a b c d', 'a b', 'a', 'a b c'];
const names = ['早餐', '午餐', '餐飲', '交通', '日用品', '教育', '住宿', 'A', 'a', 'Coffee', '分類1', '分類10', '分類2', '臺灣', '台灣', '台湾', '１２', '12', '🙂', '其他-1', '其他 1', '早餐'];
const suggestion = (note, today, categories, history) => ({ note, today, categories, history, out: suggestCategories({ note, type: 'expense', today, categories, history }) });
const child = (id, name) => ({ id, name, parentId: 'p', parentName: pick(['餐飲', '', null]) });
const past = (categoryId, note, date) => ({ categoryId, note, date });
const children = () => series(int(1, 6), () => child(hex(6), pick(names)));
const dateBefore = (today, max) => pick([addDays(today, -int(0, max)), addDays(today, -int(0, 30)), today, addDays(today, 3)]);
save('smart-categories', [
  // 一筆相符、相似度 0.5：分數剛好在 0.2 的門檻。
  suggestion('a b', '2026-12-23', [child('c1', '甲')], [past('c1', 'a c', '2026-12-23')]),
  suggestion('a b', '2026-12-23', [child('c1', '甲')], [past('c1', 'a c', '2026-06-01')]),
  suggestion('a b c', '2026-12-23', [child('c1', '甲')], [past('c1', 'a d e', '2026-12-23')]),
  suggestion('a b c', '2026-12-23', [child('c1', '甲')], [past('c1', 'a', '2026-12-23')]),
  // 只剩父分類、沒有分類、已刪除的分類、看不懂的日期與太久以前的紀錄。
  suggestion('早餐', '2026-12-23', [], [past('c1', '早餐', '2026-12-23')]),
  suggestion('早餐', '2026-12-23', [child('c1', '甲')], [past('gone', '早餐', '2026-12-23'), past('c1', '早餐', '2026/12/23'), past('c1', '早餐', '2026-02-30')]),
  suggestion('早餐', '2026-12-23', [child('c1', '甲'), child('c2', '乙')], [past('c1', '早餐', '0100-01-01'), past('c1', '早餐', '0099-01-01'), past('c2', '早餐', '0100-01-01')]),
  // 一般的混合紀錄。
  ...series(2500, () => {
    const [today, categories] = [addDays('2026-12-23', -int(0, 800)), children()];
    const history = series(int(0, 24), () => past(chance(0.05) ? 'gone' : pick(categories).id, pick(notes), dateBefore(today, 700)));
    return suggestion(pick(notes), today, categories, history);
  }),
  // 每個分類的筆數與相似度都相同，只有日期不同：順序取決於平均值的最後一位。
  ...series(2500, () => {
    const [today, categories, n] = [addDays('2026-12-23', -int(0, 800)), series(int(2, 6), () => child(hex(6), pick(names))), int(1, 4)];
    const [query, note, sameDay] = [...pick([['早餐', '早餐 蛋餅'], ['早餐店', '早餐'], ['a b', 'a b c'], ['早餐', '早餐'], ['a b c d', 'a b c']]), chance(0.3)];
    const history = categories.flatMap(({ id }) => series(n, () => past(id, note, sameDay ? today : addDays(today, -int(0, 400)))));
    return suggestion(query, today, categories, history.sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0)));
  }),
]);

// ── 週期判定 ──
const edges = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 24, 25, 26, 28, 29, 30, 31, 32, 35, 36, 343, 344, 345, 364, 365, 366, 386, 387];
save('smart-frequency', [
  [], [30], ...cross(edges, edges), ...cross([0, 1, 2, 5, 7, 9, 25, 30, 35], [1, 2, 7, 9, 30, 35], [1, 5, 9, 31, 35, 365]),
  ...series(1500, () => { const [base, spread] = pick([[1, 1], [1, 2], [7, 2], [7, 3], [30, 5], [30, 7], [365, 21], [365, 25]]); return series(int(2, 23), () => Math.max(0, base + int(-spread, spread))); }),
].map((days) => ({ days, out: matchFrequency(days) })));

// ── 固定收支偵測，最後排除已經設定的項目 ──
// 簽章的寫法存在資料庫的忽略清單裡，所以也一起核對。
globalThis.__assetPilotDb = undefined;
const { recurringSuggestionSignature } = await lib('smartAssist');
const detected = (today, transactions, plans) => {
  const out = filterExistingRecurring(detectRecurringPatterns({ transactions, today, limit: 2000 }), plans);
  return { today, transactions, plans, out: out.map((s) => ({ ...s, signature: recurringSuggestionSignature(s) })) };
};
const period = { daily: 1, weekly: 7, monthly: 30, yearly: 365 };
save('smart-recurring', series(3500, (i) => {
  const today = addDays('2026-12-23', -int(0, 800));
  const [transactions, plans] = [[], []];
  const [categoryId, accountId] = [hex(6), hex(6)]; // 各組共用時，同分的順序才看得出來
  for (let group = int(1, 5); group > 0; group--) {
    const frequency = pick(Object.keys(period));
    const currency = pick(['TWD', 'TWD', 'USD', 'usd', 'JPY', '']);
    const foreign = currency !== 'TWD' && currency !== '';
    const [rate, original] = [pick(['31.25', '30.2', '0.21', '1', '0', 'abc', '']), pick([9.99, 100, 999, 0.29, 12.345, 0, 1.005])];
    const amount = foreign ? Math.max(1, Math.round(original * (Number(rate) || 1))) : pick([0, 1, 500, 500, 15000, 1200]);
    const base = { type: pick(['expense', 'expense', 'expense', 'income', 'transfer_out']), categoryId: pick([categoryId, categoryId, hex(6), null]), accountId: pick([accountId, accountId, hex(6), null]) };
    // 最近一筆離今天的天數落在一個週期上下，下一次入帳日剛好是今天的情況才會出現。
    let date = addDays(today, -pick([0, 1, 2, period[frequency] - 1, period[frequency], period[frequency] + 1, period[frequency] + 2, int(0, 60), -1]));
    if (frequency === 'monthly' && chance(0.7)) date = date.slice(0, 8) + pick(['01', '05', '27', '28', '28', '29']);
    if (Number.isNaN(Date.parse(date)) || daysApart('1970-01-01', date) < 0) date = today;
    const jitter = pick([0, 0, 1, 2, 5]);
    for (let n = pick([2, 3, 3, 4, 5, 8, 24, 25, 26]); n > 0; n--) {
      transactions.push({
        id: hex(8), ...base, amount, date, note: pick(['房租', 'Netflix', '']),
        ...(foreign ? { originalAmount: original, currency, fxRate: rate } : { currency, fxRate: '1', originalAmount: pick([undefined, amount, amount]) }),
      });
      date = frequency === 'monthly' && !jitter
        ? new Date(Date.UTC(+date.slice(0, 4), +date.slice(5, 7) - 2, Math.min(28, +date.slice(8)))).toISOString().slice(0, 10)
        : addDays(date, -Math.max(0, period[frequency] + int(-jitter, jitter)));
    }
    if (chance(0.3)) plans.push({ ...base, amount: amount + pick([0, 0, 0, 1, -1]), currency, fxRate: pick([rate, rate, '30', null]) });
  }
  if (i % 50 === 0) transactions.push({ ...transactions[0], id: 'bad', date: '2026-02-30' }, { ...transactions[0], id: 'old', date: '0050-01-01' });
  // 資料庫依日期由新到舊送出，同一天的先後不固定。
  transactions.sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0));
  return detected(today, transactions, plans);
}));

// ── 銀行消費分類 ──
// 這個函式自己查資料庫，用記憶體裡的資料代替，只重現查詢的篩選與排序。
let tables;
globalThis.__assetPilotDb = {
  prepare(sql) {
    let rows = [];
    return {
      bind([, ...params]) {
        if (sql.includes('FROM categories')) rows = tables.categories.map((c) => ({ id: c.id, name: c.name, parent_id: 'p', parent_name: c.parentName }));
        else rows = tables.history.filter(({ date }) => params.some((start, i) => i % 2 === 0 && date >= start && date < params[i + 1])).map((h) => ({ category_id: h.categoryId, note: h.note, date: h.date }));
      },
      step() { this.row = rows.shift(); return Boolean(this.row); },
      getAsObject() { return this.row; },
      free() {},
    };
  },
};
const { getBankBackfillCategorySuggestions } = await lib('bankBackfillCategorySuggestions');
const merchants = ['全聯福利中心', '７－ＥＬＥＶＥＮ', '7-ELEVEN', ' Uber  Eats ', 'uber\u3000eats', '商店未提供', '未提供', '', '星巴克 信義店', '星巴克', 'Σίσυφος', 'İKEA', 'ﾌｧﾐﾘｰﾏｰﾄ'];
const marker = () => `[中信通知 ${series(64, () => pick([...'0123456789abcdefAF'])).join('')}]`;
const historyNote = (m) => pick([
  () => m, () => m, () => m, () => ` ${m}\n`, () => m.toUpperCase(),
  () => `${m}｜信用卡末四碼 1234｜中國信託消費通知`, () => `${m}｜信用卡末四碼 1234｜12:30｜永豐銀行信用卡消費通知`,
  () => `${m}｜信用卡末四碼 1234｜12:3｜中國信託消費通知`, () => `${m}\n｜信用卡末四碼 1234｜中國信託消費通知`, () => `${m}\u2028｜信用卡末四碼 1234｜中國信託消費通知`,
  () => `${m}\n${marker()}`, () => `${m}\r\n${marker()} \n`, () => `${m}${marker()}`, marker, () => `${m}｜信用卡末四碼 0000｜中國信託消費通知\n${marker()}`,
])();
save('smart-bank', series(2200, () => {
  const today = '2026-12-23';
  tables = { categories: children(), history: [] };
  // 三分之一的案例只有一個商家和一個分類，相符的筆數落在自動套用門檻的上下。
  const steady = chance(0.35);
  const [few, usual] = [series(steady ? 1 : int(1, 3), () => pick(merchants)), pick(tables.categories).id];
  tables.history = series(steady ? int(3, 9) : int(0, 14), () => past(steady || chance(0.8) ? usual : chance(0.1) ? 'gone' : pick(tables.categories).id, historyNote(steady || chance(0.8) ? pick(few) : pick(merchants)), addDays(today, -int(0, steady ? 90 : chance(0.7) ? 200 : 600))))
    .filter((h) => h.note !== '').sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));
  const items = series(int(1, 4), (key) => ({
    key: 'k' + key, merchant: chance(0.8) ? pick(few) : pick(merchants),
    date: tables.history.length && chance(0.3) ? addDays(pick(tables.history).date, pick([0, 1, 180, 181])) : addDays(today, -int(0, steady ? 60 : 400)),
  }));
  return { ...tables, items, out: getBankBackfillCategorySuggestions('owner', items) };
}));

// ── 期間內的入帳日 ──
const some = ['2024-02-29', '2026-01-31', '2026-08-31', '2026-12-31', '2025-06-15', '2026-02-30', '0099-12-31', '1000-01-01', '', 'abc'];
save('recurring-window', [
  // 起點早 9,998 至 10,001 天，前後各一邊會超過 10,000 期。
  ...series(4, (i) => ({ startDate: addDays('2026-12-23', -9998 - i), frequency: 'daily', afterDate: '2026-12-23', throughDate: '2026-12-31' })),
  ...series(4, (i) => ({ startDate: '1990-01-01', lastGenerated: addDays('2026-12-23', -9999 - i), frequency: 'daily', afterDate: '2026-12-23', throughDate: '2026-12-31' })),
  ...series(3000, () => {
    const after = chance(0.9) ? addDays('2026-12-23', int(-400, 400)) : pick(some);
    return {
      startDate: chance(0.6) ? addDays('2026-12-23', int(-800, 400)) : pick(some), lastGenerated: pick([null, '', undefined, addDays('2026-12-23', int(-800, 400)), pick(some)]),
      frequency: pick(['daily', 'weekly', 'monthly', 'monthly', 'yearly', 'never', '']), afterDate: after,
      throughDate: chance(0.95) && daysApart('1970-01-01', after) > 0 ? addDays(after, pick([0, 1, 7, 31, 90, 500, -5])) : pick(some), maxOccurrences: pick([undefined, undefined, 100, 1, 32, 20_000]),
    };
  }),
].map((input) => ({ ...input, out: listRecurringDatesInWindow(input) })));
