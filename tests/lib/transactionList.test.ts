import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { alsoDeleted, inBatches, planBatch, reconcile, seenVersions } from '../../components/features/transactions/list/batch.ts';
import { transactionsCsv } from '../../components/features/transactions/list/exportCsv.ts';
import { datePresets, filtersFromUrl, filtersToUrl, futureExpense, isFiltered, isOnlyMonth, monthOf, previousMonth, rangeText, readFilters, writeFilters } from '../../components/features/transactions/list/filters.ts';
import { createNamer, findRow, netOf, type Category, type Meta, type Tx } from '../../components/features/transactions/list/model.ts';
import { zhTW } from '../../lib/i18n/dictionaries/zh-TW.ts';
import { createTranslator } from '../../lib/i18n/translate.ts';

const read = (query: string) => readFilters(new URLSearchParams(query));
const tx = (id: string, more: Partial<Tx> = {}): Tx => ({ id, type: 'expense', date: '2026-02-10', amount: 100, ...more });

test('其他頁面的連結照樣讀得懂，寫回網址不會多出或少掉條件', () => {
  for (const query of [
    'type=expense&categoryId=c1&categoryMatch=exact&categorySource=report&includedInStats=1&dateFrom=2026-02-01&dateTo=2026-02-28',
    'categoryId=__uncategorized__&categorySource=report&type=expense&includedInStats=1',
    'tagIds=a%2Cb&tagMode=all&excludeTransfer=1&keyword=%E5%92%96%E5%95%A1&sort=amount_desc',
  ]) {
    const again = Object.fromEntries(writeFilters(read(query)));
    assert.deepEqual(again, Object.fromEntries(new URLSearchParams(query)));
  }
  // 頁碼、打開的那一筆和新增的動作不是篩選條件。
  assert.equal(isFiltered(read('page=3&limit=20&tx=abc&action=add&date=2026-01-01&sort=date_asc')), false);
});

test('互相矛盾或亂寫的條件會整理掉', () => {
  assert.equal(read('type=transfer&excludeTransfer=1').type, '');
  assert.equal(read('type=transfer&includedInStats=1').type, '');
  assert.equal(read('type=nothing').type, '');
  assert.deepEqual([read('categoryMatch=exact&categorySource=report').categoryMatch, read('categorySource=report').categorySource], ['', '']);
  assert.deepEqual([read('dateFrom=2026-02-30').dateFrom, read('dateTo=abc').dateTo, read('sort=drop').sort, read('tagMode=all').tagMode], ['', '', '', '']);
});

test('日期快選跨年與月底都對，並寫出實際的範圍', () => {
  const at = (today: string) => Object.fromEntries(datePresets(today).map(({ id, from, to }) => [id, `${from}~${to}`]));
  assert.deepEqual(at('2026-01-31'), {
    today: '2026-01-31~2026-01-31', week: '2026-01-26~2026-02-01', month: '2026-01-01~2026-01-31',
    lastMonth: '2025-12-01~2025-12-31', threeMonths: '2025-11-01~2026-01-31', year: '2026-01-01~2026-12-31',
  });
  // 一週從星期一開始：星期一當天、星期日和跨年都在對的那一週。
  assert.deepEqual(['2026-12-21', '2026-12-24', '2026-12-27', '2026-12-28', '2027-01-01'].map((day) => at(day).week), [
    '2026-12-21~2026-12-27', '2026-12-21~2026-12-27', '2026-12-21~2026-12-27', '2026-12-28~2027-01-03', '2026-12-28~2027-01-03',
  ]);
  assert.equal(at('2028-02-10').month, '2028-02-01~2028-02-29');
  assert.equal(rangeText('2026-12-01', '2026-12-31', '2026-12-24'), '12/1–12/31');
  assert.equal(rangeText('2025-12-01', '2026-01-31', '2026-01-31'), '2025/12/1–1/31');
  assert.equal(rangeText('2026-12-24', '2026-12-24', '2026-12-24'), '12/24');
  assert.equal(rangeText('', '2026-12-24', '2026-12-24'), '–12/24');
});

test('批次操作先算好會改哪些、略過哪些', () => {
  const rows = [tx('a'), tx('in', { type: 'income' }), tx('o', { type: 'transfer_out', linkedId: 'i' }), tx('i', { type: 'transfer_in', linkedId: 'o' }), tx('m', { linkedId: 'f' }), tx('f', { isFxFee: true, linkedId: 'm' })];
  const ids = (plan: { targets: Tx[] }) => plan.targets.map(({ id }) => id).join();
  const food = { id: 'c', name: '餐飲', type: 'expense' } as Category;
  const category = planBatch(rows, 'category', food);
  assert.equal(ids(category), 'a,m');
  assert.deepEqual([category.skippedTransfers, category.skippedFees, category.skippedKind], [2, 1, 1]);
  assert.equal(ids(planBatch(rows, 'date')), 'a,in,o,i,m');
  assert.equal(ids(planBatch(rows, 'addTags')), 'a,in,m,f');
  // 伺服器會連另一邊一起刪，兩邊都送的話，分批時後面那批會找不到。
  assert.equal(ids(planBatch(rows, 'delete')), 'a,in,o,m');
  assert.equal(alsoDeleted(rows), 0);
  assert.equal(alsoDeleted([rows[2], rows[5]]), 1); // 轉帳在清單上是一筆，另一邊不另外算
  assert.deepEqual(inBatches(Array.from({ length: 1001 }, (_, i) => i)).map((batch) => batch.length), [500, 500, 1]);
  assert.deepEqual(inBatches([]), []);
  assert.equal(netOf(rows), -200); // 100 收入，三筆支出 300，轉帳不算
});

test('清單重讀後核對選取：不在的拿掉，改過的換成新的，沒變就不動', () => {
  const byId = (rows: Tx[]) => new Map(rows.map((row) => [row.id, row] as const));
  const [a, b, c] = [tx('a', { updatedAt: 1 }), tx('b', { updatedAt: 1 }), tx('c')];
  const selected = byId([a, b, c]);
  assert.equal(reconcile(selected, byId([a, b, c, tx('d')])), selected);
  const newer = tx('b', { amount: 999, updatedAt: 2 });
  assert.deepEqual([...reconcile(selected, byId([newer, c])).values()], [newer, c]);
  assert.deepEqual(seenVersions([a, newer, c]), { a: 1, b: 2 }); // 沒有版本的不送，伺服器就不檢查
});

const meta: Meta = {
  accounts: [{ id: 'bank', name: '薪轉戶' }, { id: 'card', name: '回饋卡' }],
  categories: [{ id: 'food', name: '餐飲', type: 'expense' }, { id: 'lunch', name: '午餐', type: 'expense', parentId: 'food' }], tags: [],
};

test('名稱：備註優先，轉帳一律寫成從哪裡到哪裡', () => {
  const name = createNamer(meta, { transfer: '轉帳', uncategorized: '未分類', noAccount: '沒有指定帳戶' });
  assert.deepEqual(name(tx('a', { note: ' 水餃 ', categoryId: 'lunch', accountId: 'card' })), { title: '水餃', category: '午餐', parent: '餐飲', color: undefined, account: '回饋卡', detail: '午餐 · 回饋卡' });
  const bare = name(tx('a', { categoryId: 'lunch', accountId: 'card' }));
  assert.deepEqual([bare.title, bare.detail], ['午餐', '回饋卡']); // 主行已經是分類，次行不重複
  assert.deepEqual([name(tx('a')).title, name(tx('a')).account], ['未分類', '沒有指定帳戶']);
  const out = name(tx('o', { type: 'transfer_out', accountId: 'bank', toAccountId: 'card', note: ' 繳卡費 ' }));
  const into = name(tx('i', { type: 'transfer_in', accountId: 'card', toAccountId: 'bank' }));
  assert.deepEqual([out.title, out.detail, into.title, into.detail], ['薪轉戶 → 回饋卡', '轉帳 · 繳卡費', '薪轉戶 → 回饋卡', '轉帳']);
  assert.deepEqual([out.sides, into.sides], [{ from: '薪轉戶', to: '回饋卡' }, { from: '薪轉戶', to: '回饋卡' }]);
  assert.equal(name(tx('o', { type: 'transfer_out', accountId: 'bank' })).title, '薪轉戶 → 沒有指定帳戶');
  assert.equal(createNamer(null, { transfer: '轉帳', uncategorized: '未分類', noAccount: '沒有指定帳戶' })(tx('o', { type: 'transfer_out', accountId: 'bank' })).title, '轉帳');
});

test('網址指向轉入那一筆時，找得到清單上合併的那一列；手續費不會找錯', () => {
  const rows = [tx('o', { type: 'transfer_out', linkedId: 'i' }), tx('m', { linkedId: 'f' })];
  assert.deepEqual(['o', 'i', 'm', 'f', 'x', null].map((id) => findRow(rows, id)?.id), ['o', 'o', 'm', undefined, undefined, undefined]);
});

test('匯出：分類寫完整、公式加單引號、手續費寫出原交易', () => {
  const csv = transactionsCsv([
    tx('m', { note: '=1+1', categoryId: 'lunch', accountId: 'card', currency: 'USD', originalAmount: 20, fxRate: '31.45', amount: 629, fxFee: 9, linkedId: 'f' }),
    tx('f', { note: '手續費, "自動"', amount: 9, isFxFee: true, linkedId: 'm' }),
  ], meta).split('\r\n');
  assert.equal(csv[1], "2026-02-10,支出,餐飲 > 午餐,629,USD,20,31.45,629,9,回饋卡,,否,[],'=1+1,");
  assert.equal(csv[2], '2026-02-10,支出,,9,TWD,9,1,9,0,,,否,[],"手續費, ""自動""",USD 20');
});

test('匯出的內容和 App 一字不差', () => {
  const { meta, rows, csv } = JSON.parse(readFileSync('shared/design/transactions-csv-cases.json', 'utf8'));
  assert.equal(transactionsCsv(rows, meta), csv);
});

test('交易頁的文字沒有漏譯的動態鍵', () => {
  const t = createTranslator(zhTW as never);
  const keys = [
    ...['expense', 'income', 'transfer', 'future', 'all'].map((key) => `type.${key}`), ...['date_desc', 'date_asc', 'amount_desc', 'amount_asc'].map((key) => `sort.${key}`),
    ...['today', 'week', 'month', 'lastMonth', 'threeMonths', 'year'].map((key) => `preset.${key}`), ...['category', 'tags', 'date', 'delete'].map((key) => `batch.title.${key}`),
    ...['category', 'tags', 'date'].map((key) => `batch.hint.${key}`), ...['move', 'open', 'close', 'select', 'search', 'add', 'help'].map((key) => `keys.${key}`),
  ];
  for (const key of keys) assert.notEqual(t(`ui.tx.${key}`), `ui.tx.${key}`);
});

test('沒有條件時看這個月，寫回網址再讀出來一定一樣', () => {
  const today = '2026-12-24';
  const from = (query: string) => filtersFromUrl(new URLSearchParams(query), today);
  const month = { dateFrom: '2026-12-01', dateTo: '2026-12-31' };
  for (const query of ['', 'action=add', 'action=add&date=2026-11-02', 'tx=abc', 'page=2&limit=20', 'sort=amount_desc', 'dateFrom=2026-02-30', 'period=other']) {
    assert.deepEqual([from(query).dateFrom, from(query).dateTo], [month.dateFrom, month.dateTo], query);
  }
  for (const query of ['period=all', 'accountId=a', 'tagIds=t', 'categoryId=__uncategorized__', 'keyword=x']) assert.equal(from(query).dateFrom + from(query).dateTo, '', query);
  assert.equal(from('dateFrom=2026-01-05').dateTo, '');

  const url = (query: string, patch = {}) => filtersToUrl({ ...from(query), ...patch }, today).toString();
  assert.equal(url(''), '');
  assert.equal(url('', { dateFrom: '', dateTo: '' }), 'period=all');
  assert.equal(url('', { accountId: 'a' }), 'accountId=a&dateFrom=2026-12-01&dateTo=2026-12-31');
  assert.equal(url('accountId=a', { accountId: '' }), 'period=all'); // 本來就看全部日期，拿掉條件不會變成本月
  assert.equal(url('period=all', { accountId: 'a' }), 'accountId=a');
  assert.equal(url('', previousMonth('2026-12')), 'dateFrom=2026-11-01&dateTo=2026-11-30');
  for (const query of ['', 'period=all', 'sort=amount_asc', 'sort=amount_asc&period=all', 'accountId=a', 'dateFrom=2026-11-01&dateTo=2026-11-30', 'keyword=x&dateFrom=2026-12-01&dateTo=2026-12-31']) {
    assert.deepEqual(from(filtersToUrl(from(query), today).toString()), from(query), query);
  }
});

test('認得出整個月，跨年的上個月也對', () => {
  assert.equal(monthOf(read('dateFrom=2028-02-01&dateTo=2028-02-29')), '2028-02');
  assert.equal(monthOf(read('dateFrom=2026-02-01&dateTo=2026-02-27')), '');
  assert.equal(monthOf(read('dateFrom=2026-01-01&dateTo=2026-02-28')), '');
  assert.equal(monthOf(read('')), '');
  assert.deepEqual(previousMonth('2026-01'), { dateFrom: '2025-12-01', dateTo: '2025-12-31' });
  assert.equal(isOnlyMonth(read('dateFrom=2026-02-01&dateTo=2026-02-28')), true);
  assert.equal(isOnlyMonth(read('dateFrom=2026-02-01&dateTo=2026-02-28&type=expense')), false);
});

test('合計裡的未來支出：算得準才寫', () => {
  const today = '2026-12-24';
  const month = read('dateFrom=2026-12-01&dateTo=2026-12-31');
  const days = { '2026-12-31': { expense: 400 }, '2026-12-28': { expense: 2000 }, '2026-12-24': { expense: 5 } };
  const rows = Object.keys(days).map((date) => ({ date }));
  assert.equal(futureExpense(month, today, rows, 3, days), 2400);
  assert.equal(futureExpense(month, today, rows, 99, days), 2400); // 已經讀到今天，後面的日期都齊了
  assert.equal(futureExpense(month, today, rows.slice(0, 2), 99, days), 0); // 還在未來的日期裡，不確定
  assert.equal(futureExpense({ ...month, sort: 'amount_desc' }, today, rows, 99, days), 0);
  assert.equal(futureExpense({ ...month, sort: 'amount_desc' }, today, rows, 3, days), 2400);
  assert.equal(futureExpense(read('dateFrom=2026-11-01&dateTo=2026-11-30'), today, rows, 3, days), 0);
  assert.equal(futureExpense(read(''), today, rows, 3, days), 0);
});
