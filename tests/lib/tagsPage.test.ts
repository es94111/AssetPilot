import assert from 'node:assert/strict';
import test from 'node:test';
import { categoryStyle } from '../../lib/categoryStyle.ts';
import { byMonth, statsUrl, tagColor, tagHref, tagNameTaken, type Tag } from '../../components/features/tags/model.ts';

const tag = (id: string, name: string): Tag => ({ id, name, color: '#94a3b8', isActive: true, usageCount: 0 });

test('全形、大小寫、多餘空白不同也算同名，和伺服器一樣', () => {
  const tags = [tag('a', 'Trip 東京')];
  assert.equal(tagNameTaken(tags, '', ' ｔｒｉｐ　東京 '), true);
  assert.equal(tagNameTaken(tags, 'a', 'trip 東京'), false);
  assert.equal(tagNameTaken(tags, '', 'Trip 大阪'), false);
});

test('沒選過顏色的標籤是灰色，不會變成深藍色', () => {
  for (const color of ['#94A3B8', '', null]) assert.equal(categoryStyle({ name: '', color: tagColor(color) }).tone, 0);
  assert.equal(tagColor('#26567F'), '#26567f');
});

test('統計的網址只帶有設定的條件，只選一個標籤時沒有「全部都有」', () => {
  assert.equal(statsUrl({ from: '', to: '', ids: [], all: true }), '/api/tags/stats');
  assert.equal(statsUrl({ from: '2026-01-01', to: '2026-12-31', ids: ['a'], all: true }), '/api/tags/stats?dateFrom=2026-01-01&dateTo=2026-12-31&tagIds=a&tagMode=any');
  assert.equal(statsUrl({ from: '', to: '', ids: ['a', 'b'], all: true }), '/api/tags/stats?tagIds=a%2Cb&tagMode=all');
  assert.equal(tagHref('a'), '/finance/transactions?tagIds=a');
});

test('月份由新到舊，月合計等於各分類相加，金額大的在前面', () => {
  const months = byMonth([
    { month: '2026-01', categoryId: 'x', expense: 10, income: 0, count: 1 }, { month: '2026-12', categoryId: 'y', expense: 5, income: 0, count: 1 },
    { month: '2026-12', categoryId: null, expense: 30, income: 7, count: 2 },
  ]);
  assert.deepEqual(months.map(({ month, expense, income, count }) => [month, expense, income, count]), [['2026-12', 35, 7, 3], ['2026-01', 10, 0, 1]]);
  assert.deepEqual(months[0].rows.map(({ categoryId }) => categoryId), [null, 'y']);
});
