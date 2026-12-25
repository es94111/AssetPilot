import assert from 'node:assert/strict';
import test from 'node:test';
import { ApiResponseError } from '../../lib/clientApi.ts';
import { categoryStyle } from '../../lib/categoryStyle.ts';
import { UnclearReply, type LedgerApi } from '../../lib/saveOnce.ts';
import {
  AUTO, categoryHref, columnsFor, GREY, groupCategories, moved, moveTargets, nameTaken, searchGroups, swatchOf, SWATCHES, usedBy, type Category,
} from '../../components/features/categories/model.ts';
import { findUses, LeftOver, moveAndDelete } from '../../components/features/categories/remove.ts';

const category = (id: string, parentId = '', more: Partial<Category> = {}): Category => ({ id, name: id, type: 'expense', color: null, parentId, ...more });
const all = [category('餐飲'), category('早餐', '餐飲'), category('晚餐', '餐飲'), category('交通'), category('落單', '不見了'), category('薪資', '', { type: 'income' })];

const used = all.map((row) => ({ ...row, usedCount: { 餐飲: 2, 早餐: 5 }[row.id] ?? 0, usedThisYear: { 餐飲: 1, 早餐: 2 }[row.id] ?? 0 }));

test('分組照伺服器的順序，父分類不見的子分類仍然看得到', () => {
  assert.deepEqual(groupCategories(all, 'expense').map(({ parent, children }) => [parent.id, children.map(({ id }) => id)]), [['餐飲', ['早餐', '晚餐']], ['交通', []], ['落單', []]]);
});

test('搜尋父分類留整組，搜尋子分類只留符合的', () => {
  const groups = groupCategories(all, 'expense');
  assert.equal(searchGroups(groups, ' 餐飲 ')[0].children.length, 2);
  assert.deepEqual(searchGroups(groups, '晚').map(({ parent, children }) => [parent.id, children.map(({ id }) => id)]), [['餐飲', ['晚餐']]]);
  assert.deepEqual(searchGroups(groups, '沒有'), []);
});

test('分類的卡片排成多欄時，每一欄都用得到，右邊不會空一欄', () => {
  const cards = (...children: number[]) => children.map((count, at) => ({ parent: category(`${at}`), children: Array.from({ length: count }, (_, i) => category(`${at}-${i}`, `${at}`)) }));
  // 預設的八個支出分類：給 5 欄或 6 欄時，兩張一疊只用到 4 欄。
  const expense = cards(5, 5, 5, 5, 5, 5, 4, 4);
  assert.deepEqual([2, 3, 4, 5, 6].map((most) => columnsFor(expense, most)), [2, 3, 4, 4, 4]);
  assert.equal(columnsFor(cards(0, 0, 0), 5), 3);
  assert.equal(columnsFor(cards(9, 0, 0, 0), 2), 2); // 一張很高，其他的疊在另一欄
  assert.equal(columnsFor(cards(3), 4), 1);
  assert.equal(columnsFor([], 4), 1);
});

test('父分類的筆數包含子分類', () => {
  assert.deepEqual(usedBy(used, '餐飲'), { total: 7, year: 3 });
  assert.deepEqual(usedBy(used, '早餐'), { total: 5, year: 2 });
  assert.deepEqual(usedBy(used, '交通'), { total: 0, year: 0 });
  assert.deepEqual(usedBy(used, '已經刪掉'), { total: 0, year: 0 });
});

test('刪除前寫的筆數重新讀；讀不到或看不懂時不能當成沒有交易', async () => {
  const find = (reply: unknown) => findUses({ send: async () => ({}), get: async (url) => {
    if (url === '/api/categories?usage=1') return reply;
    if (url === '/api/recurring') return [{ categoryId: '早餐', note: '訂餐', type: 'expense' }];
    throw new TypeError('斷線');
  } }, ['餐飲', '早餐', '晚餐'], '2026-12', { unnamed: '餐飲', budget: '預算' });
  assert.deepEqual(await find(used), { total: 7, rules: ['訂餐'], plans: [] });
  for (const odd of [{}, null, all]) await assert.rejects(find(odd), UnclearReply);
});

test('同一層才不能同名，自己不算', () => {
  assert.equal(nameTaken(all, { id: '', name: ' 餐飲 ', type: 'expense', parentId: '' }), true);
  assert.equal(nameTaken(all, { id: '餐飲', name: '餐飲', type: 'expense', parentId: '' }), false);
  assert.equal(nameTaken(all, { id: '', name: '早餐', type: 'expense', parentId: '' }), false);
  assert.equal(nameTaken(all, { id: '', name: '餐飲', type: 'income', parentId: '' }), false);
});

test('刪除父分類時，不能把交易改到一起刪掉的子分類或另一種收支', () => {
  assert.deepEqual(moveTargets(all, all[0]).map(({ id }) => id), ['交通', '落單']);
  assert.deepEqual(moveTargets(all, all[1]).map(({ id }) => id), ['餐飲', '晚餐', '交通', '落單']);
});

test('選的顏色就是畫面上的顏色，自動依名稱，灰色是「其他」', () => {
  SWATCHES.forEach((color, index) => assert.equal(categoryStyle({ name: '隨便', color }).tone, index + 1));
  assert.equal(categoryStyle({ name: '隨便', color: GREY }).tone, 0);
  assert.equal(categoryStyle({ name: '餐飲', color: AUTO }).tone, categoryStyle({ name: '餐飲' }).tone);
  assert.notEqual(categoryStyle({ name: '餐飲', color: AUTO }).tone, 0);
  const old = (hex: string) => hex === AUTO;
  assert.deepEqual([null, AUTO, GREY, SWATCHES[3].toUpperCase(), '#123456'].map((color) => swatchOf(color, old)), ['auto', 'auto', 'grey', 3, 'custom']);
});

test('連到交易頁：今年的帶日期，全部的不帶', () => {
  assert.equal(categoryHref('a b'), '/finance/transactions?categoryId=a+b');
  assert.equal(categoryHref('a', '2026-12-25'), '/finance/transactions?categoryId=a&dateFrom=2026-01-01&dateTo=2026-12-31');
  assert.deepEqual(moved(['a', 'b', 'c'], 2, 0), ['c', 'a', 'b']);
});

/** 假的伺服器：交易改了分類就不會再出現在清單。 */
function server(rows: { id: string; isFxFee?: boolean; updatedAt: number }[], fail?: (call: number) => Error | undefined) {
  const calls: string[] = [], left = [...rows];
  let batches = 0;
  const api: LedgerApi = {
    get: async () => ({ items: left.slice(0, 500), total: left.length }),
    send: async (method, url, body: any) => {
      calls.push(`${method} ${url}`);
      if (method === 'DELETE') return { ok: true };
      const error = fail?.(++batches);
      if (error) throw error;
      assert.ok(body.ids.length <= 500);
      assert.deepEqual(Object.keys(body.expected_updated_at), body.ids);
      // 手續費跟著原交易走。
      const ids = new Set(body.ids);
      for (let at = left.length - 1; at >= 0; at -= 1) if (ids.has(left[at].id) || ids.has(left[at].id.replace('-fee', ''))) left.splice(at, 1);
      return { updated: body.ids.length };
    },
  };
  return { api, calls, left };
}

test('超過 500 筆分批改完才刪除，手續費不單獨送', async () => {
  const rows = Array.from({ length: 1100 }, (_, index) => ({ id: `t${index}`, updatedAt: index + 1 }));
  const { api, calls } = server([...rows, { id: 't0-fee', isFxFee: true, updatedAt: 1 }]);
  assert.equal(await moveAndDelete(api, 'old', 'new'), 1100);
  assert.deepEqual(calls, [...Array(3).fill('POST /api/transactions/batch-update'), 'DELETE /api/categories/old']);
});

test('中途失敗就不刪，再執行一次會接著做完', async () => {
  let broken = true;
  const { api, calls, left } = server(Array.from({ length: 600 }, (_, index) => ({ id: `t${index}`, updatedAt: 1 })), (call) => (broken && call === 2 ? new TypeError('斷線') : undefined));
  await assert.rejects(moveAndDelete(api, 'old', 'new'), TypeError);
  assert.equal(left.length, 100);
  assert.ok(!calls.some((call) => call.startsWith('DELETE')));
  broken = false;
  assert.equal(await moveAndDelete(api, 'old', 'new'), 100);
  assert.equal(calls.at(-1), 'DELETE /api/categories/old');
});

test('剩下不能改的交易時不刪；別處已經刪掉的當成刪好了', async () => {
  const { api, calls } = server([{ id: 'x-fee', isFxFee: true, updatedAt: 1 }]);
  await assert.rejects(moveAndDelete(api, 'old', 'new'), (error) => error instanceof LeftOver && error.count === 1);
  assert.deepEqual(calls, []);
  const gone: LedgerApi = { get: async () => ({ items: [], total: 0 }), send: async () => { throw new ApiResponseError(404, '找不到', 'NotFound'); } };
  assert.equal(await moveAndDelete(gone, 'old', null), 0);
});
