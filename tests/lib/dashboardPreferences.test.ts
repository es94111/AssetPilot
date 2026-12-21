import assert from 'node:assert/strict';
import test from 'node:test';
import {
  DASHBOARD_MODULE_IDS,
  normalizeDashboardLayout,
  parseDashboardLayoutCookie,
  parseDashboardLayoutCookieOrNull,
  parseDashboardLayout,
  resolveDashboardLayoutPreference,
  serializeDashboardLayoutCookie,
} from '../../lib/dashboardPreferences.ts';
import { dashboardLayoutCookieName } from '../../lib/dashboardPreferenceCookies.ts';

test('dashboard layout keeps a deterministic allowlisted order', () => {
  const layout = normalizeDashboardLayout({
    moduleOrder: ['whyChanged', 'assets', 'whyChanged', 'unknown'],
    hiddenModules: ['assets', 'unknown', 'assets'],
  });

  assert.deepEqual(layout.moduleOrder.slice(0, 2), ['whyChanged', 'assets']);
  assert.deepEqual(new Set(layout.moduleOrder), new Set(DASHBOARD_MODULE_IDS));
  assert.deepEqual(layout.hiddenModules, ['assets']);
});

test('dashboard layout safely falls back for invalid JSON and future fields', () => {
  assert.deepEqual(parseDashboardLayout('{broken'), normalizeDashboardLayout(null));
  assert.deepEqual(
    parseDashboardLayout(JSON.stringify({ version: 99, moduleOrder: ['attention'], extra: true })),
    normalizeDashboardLayout({ moduleOrder: ['attention'] })
  );
});

test('dashboard layout cookies are isolated per account and round-trip locally', () => {
  const layout = normalizeDashboardLayout({
    moduleOrder: ['spending', 'summary'],
    hiddenModules: ['assets'],
  });
  const cookie = serializeDashboardLayoutCookie(layout);

  assert.notEqual(dashboardLayoutCookieName('user-1'), dashboardLayoutCookieName('user-2'));
  assert.deepEqual(parseDashboardLayoutCookie(cookie), layout);
  assert.deepEqual(parseDashboardLayoutCookie('%'), normalizeDashboardLayout(null));
});

test('valid local dashboard preference wins over the legacy database preference', () => {
  const local = normalizeDashboardLayout({
    moduleOrder: ['recent', 'summary'],
    hiddenModules: ['assets'],
  });
  const legacy = normalizeDashboardLayout({
    moduleOrder: ['spending', 'heatmap'],
    hiddenModules: ['recent'],
  });

  assert.deepEqual(
    resolveDashboardLayoutPreference(
      serializeDashboardLayoutCookie(local),
      JSON.stringify(legacy),
    ),
    local,
  );
});

test('an explicitly saved local default prevents the legacy preference from returning', () => {
  const defaults = normalizeDashboardLayout(null);
  const legacy = normalizeDashboardLayout({ moduleOrder: ['spending', 'heatmap'] });

  assert.deepEqual(
    resolveDashboardLayoutPreference(
      serializeDashboardLayoutCookie(defaults),
      JSON.stringify(legacy),
    ),
    defaults,
  );
});

test('missing or invalid local dashboard cookie falls back to a valid legacy preference', () => {
  const legacy = normalizeDashboardLayout({
    moduleOrder: ['spending', 'heatmap'],
    hiddenModules: ['recent'],
  });

  assert.equal(parseDashboardLayoutCookieOrNull(undefined), null);
  assert.equal(parseDashboardLayoutCookieOrNull('%'), null);
  assert.deepEqual(
    resolveDashboardLayoutPreference('%', JSON.stringify(legacy)),
    legacy,
  );
  assert.deepEqual(
    resolveDashboardLayoutPreference(undefined, '{broken'),
    normalizeDashboardLayout(null),
  );
});

test('empty legacy dashboard object falls back to the current defaults', () => {
  assert.deepEqual(
    resolveDashboardLayoutPreference(undefined, '{}'),
    normalizeDashboardLayout(null),
  );
});

test('legacy dashboard preference keeps the amount summary first and maps hidden incomeRecent to recent', () => {
  const legacy = {
    moduleOrder: ['assets', 'incomeRecent', 'spending'],
    hiddenModules: ['incomeRecent'],
  };

  const layout = resolveDashboardLayoutPreference(undefined, JSON.stringify(legacy));

  assert.deepEqual(layout.moduleOrder.slice(0, 4), [
    'summary',
    'assets',
    'incomeRecent',
    'recent',
  ]);
  assert(layout.hiddenModules.includes('incomeRecent'));
  assert(layout.hiddenModules.includes('recent'));
});

test('the default homepage prioritizes money, the spending heatmap, and category totals', () => {
  const layout = normalizeDashboardLayout(null);

  assert.deepEqual(layout.moduleOrder.slice(0, 4), ['summary', 'heatmap', 'spending', 'recent']);
  assert.deepEqual(layout.hiddenModules, [
    'attention',
    'whyChanged',
    'cashOutlook',
    'savingsScenario',
    'goalReminders',
    'portfolioHealth',
    'incomeRecent',
  ]);
});

test('adding homepage modules preserves saved order and visibility', () => {
  const layout = normalizeDashboardLayout({
    version: 2,
    moduleOrder: ['spending', 'assets', 'attention'],
    hiddenModules: ['assets'],
  });

  assert.deepEqual(layout.moduleOrder.slice(0, 3), ['spending', 'assets', 'attention']);
  assert.equal(new Set(layout.moduleOrder).size, DASHBOARD_MODULE_IDS.length);
  assert(layout.moduleOrder.includes('summary'));
  assert(layout.moduleOrder.includes('heatmap'));
  assert(layout.moduleOrder.includes('recent'));
  assert.deepEqual(layout.hiddenModules, ['assets']);
});
