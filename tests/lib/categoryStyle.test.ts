import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { categoryColor, categoryStyle } from '@/lib/categoryStyle';
import rules from '@/shared/design/categories.json';
import cases from '@/shared/design/category-cases.json';
import tokens from '@/shared/design/tokens.json';

for (const { icon, tone, kind, ...input } of cases) {
  test(`${input.parent ? `${input.parent}／` : ''}${input.name} ${input.color} ${kind}`, () => {
    assert.deepEqual(categoryStyle({ ...input, kind: kind as 'income' | 'expense' }), { icon, tone });
  });
}

test('存的是新分類色時，名稱不會改變顏色', () => {
  const color = tokens.color.cat9.light.toUpperCase();
  assert.equal(categoryStyle({ name: '早餐', parent: '餐飲', color }).tone, 9);
});

test('看不懂的顏色當成沒有顏色', () => {
  assert.equal(categoryStyle({ name: '沒看過', color: 'red' }).tone, 0);
  assert.equal(categoryStyle({ name: '沒看過', color: null, parent: null }).tone, 0);
});

test('分類色由樣式變數提供', () => {
  assert.equal(categoryColor(0), 'var(--cat-other)');
  assert.equal(categoryColor(10), 'var(--cat10)');
});

test('每個分類圖示在 <CategoryIcon> 都有對應', () => {
  const source = readFileSync(new URL('../../components/ui/CategoryIcon.tsx', import.meta.url), 'utf8');
  const table = source.slice(source.indexOf('const ICONS'), source.indexOf('};'));
  const known = new Set([...table.matchAll(/^ {2}'?([a-z0-9-]+)'?: /gm)].map((match) => match[1]));
  const missing = [...rules.icons.map(({ icon }) => icon), 'banknote', 'tag'].filter((icon) => !known.has(icon));
  assert.deepEqual(missing, []);
});
