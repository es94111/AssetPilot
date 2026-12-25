import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import test from 'node:test';
import { activeQuickNav, QUICK_NAV, sectionOf, SECTIONS, tabOf } from '../../components/layout/navigation.ts';
import { normalizeTerm, pageEntries, searchEntries } from '../../components/layout/searchIndex.ts';
import { zhTW } from '../../lib/i18n/dictionaries/zh-TW.ts';
import { createTranslator } from '../../lib/i18n/translate.ts';

const t = createTranslator(zhTW as never);
const entries = pageEntries(t);
const find = (query: string) => searchEntries(entries, query).map(entry => entry.path);

test('目前所在的區以整區的網址判斷', () => {
  const expected: Record<string, string | undefined> = {
    '/dashboard': 'home',
    '/finance/transactions': 'transactions', '/finance/calendar': 'transactions', '/finance/invoices': 'transactions', '/finance/reconciliation': 'transactions',
    '/finance/accounts': 'accounts',
    '/stocks/portfolio': 'invest', '/stocks/transactions': 'invest', '/stocks/dividends': 'invest', '/stocks/realized': 'invest', '/stocks/performance': 'invest', '/stocks/settings': 'invest', '/stocks/new-page': 'invest',
    '/finance/budget': 'planning', '/finance/goals': 'planning', '/finance/recurring': 'planning',
    '/finance/reports': 'analysis', '/finance/info-board': 'analysis',
    '/settings/account': 'settings', '/settings/mcp-connections': 'settings', '/finance/categories': 'settings', '/finance/tags': 'settings', '/settings': 'settings',
    '/more': undefined, '/login': undefined, '/stocksale': undefined,
  };
  for (const [pathname, id] of Object.entries(expected)) assert.equal(sectionOf(pathname)?.id, id, pathname);
});

test('沒有自己分頁的頁面，亮在它所屬的分頁上', () => {
  assert.equal(tabOf(sectionOf('/settings/mcp-connections'), '/settings/mcp-connections')?.path, '/settings/mcp');
  assert.equal(tabOf(sectionOf('/settings'), '/settings')?.path, '/settings');
  assert.equal(tabOf(sectionOf('/settings/account'), '/settings/account')?.path, '/settings/account');
  assert.equal(tabOf(sectionOf('/settings/new-page'), '/settings/new-page'), null);
  assert.equal(tabOf(sectionOf('/finance/accounts'), '/finance/accounts'), null);
});

test('導覽裡的每個網址都有頁面，每個名稱都有文字', () => {
  const paths = [...SECTIONS.flatMap(section => [section.path, ...section.tabs.flatMap(item => [item.path, ...(item.also ?? [])])]), ...Object.values(QUICK_NAV).map(item => item.path)];
  for (const path of paths) assert.ok(existsSync(new URL(`../../app/(shell)${path}/page.tsx`, import.meta.url)), path);
  const labels = [...SECTIONS.flatMap(section => [section.label, ...section.tabs.map(item => item.label)]), ...Object.values(QUICK_NAV).map(item => item.label)];
  for (const label of labels) assert.notEqual(t(label), label, label);
});

test('底部導覽先比對單頁的格子，再比對整區，都不是就亮更多', () => {
  assert.equal(activeQuickNav('/dashboard', ['transactions', 'invest']), 'home');
  assert.equal(activeQuickNav('/stocks/transactions', ['transactions', 'invest']), 'invest');
  assert.equal(activeQuickNav('/finance/calendar', ['transactions', 'invest']), 'transactions');
  assert.equal(activeQuickNav('/finance/calendar', ['transactions', 'calendar']), 'calendar');
  assert.equal(activeQuickNav('/finance/invoices', ['transactions', 'calendar']), 'transactions');
  assert.equal(activeQuickNav('/finance/accounts', ['transactions', 'invest']), 'more');
  assert.equal(activeQuickNav('/more', ['transactions', 'invest']), 'more');
  assert.equal(activeQuickNav('/settings/account', ['transactions', 'invest']), 'more');
});

test('搜尋認得同義詞，最符合的排第一', () => {
  const first: Record<string, string> = {
    載具: '/finance/invoices', 發票: '/finance/invoices', 密碼: '/settings/account', 卡費: '/finance/accounts', 匯出: '/settings/export',
    貸款: '/finance/goals', 資訊版: '/finance/info-board', 訂閱: '/finance/recurring', 儀表板: '/dashboard', 定期定額: '/stocks/settings', 手續費: '/stocks/portfolio#stock-settings', 證交稅: '/stocks/portfolio#stock-settings', 備份: '/settings/export',
    ＡＰＩ: '/settings/api-integration', 信用卡帳單: '/finance/accounts', 投資交易: '/stocks/transactions', PASSKEY: '/settings/account', 深色: '/settings', 漲跌顏色: '/settings', 復原碼: '/settings/account',
  };
  for (const [query, path] of Object.entries(first)) assert.equal(find(query)[0], path, query);
});

test('搜尋不到時是空的，空白不算搜尋', () => {
  assert.deepEqual(find('zzzz'), []);
  assert.deepEqual(find('   '), []);
  assert.equal(normalizeTerm(' Ｃtrl　K '), 'ctrlk');
});

test('每一頁都找得到自己的名稱', () => {
  for (const entry of entries) assert.ok(find(entry.label).includes(entry.path), entry.label);
});
