import assert from 'node:assert/strict';
import test from 'node:test';
import {
  DEFAULT_QUICK_NAV, legacyNavStorageKey, normalizeQuickNav, parseQuickNav, quickNavStorageKey,
} from '../../lib/navigationPreferences.ts';

const legacy = (ids: unknown) => parseQuickNav(null, JSON.stringify(ids));

test('手機底部永遠是兩格，不足時用預設補滿', () => {
  assert.deepEqual(DEFAULT_QUICK_NAV, ['transactions', 'invest']);
  assert.deepEqual(normalizeQuickNav(['calendar', 'goals', 'analysis']), ['calendar', 'goals']);
  assert.deepEqual(normalizeQuickNav(['accounts']), ['accounts', 'transactions']);
  assert.deepEqual(normalizeQuickNav(['transactions']), ['transactions', 'invest']);
  assert.deepEqual(normalizeQuickNav(['accounts', 'accounts', 'future', 3]), ['accounts', 'transactions']);
  assert.deepEqual(normalizeQuickNav('壞掉的資料'), DEFAULT_QUICK_NAV);
});

test('舊設定拿掉首頁後取前兩個，名稱換成新的', () => {
  assert.deepEqual(legacy(['home', 'transactions', 'stocks']), ['transactions', 'invest']);
  assert.deepEqual(legacy(['home', 'stocks', 'accounts', 'reports']), ['invest', 'accounts']);
  assert.deepEqual(legacy(['reports', 'budget', 'home', 'goals']), ['analysis', 'planning']);
  assert.deepEqual(legacy(['home']), DEFAULT_QUICK_NAV);
  assert.deepEqual(legacy({ destinationIds: ['calendar', 'goals'] }), ['calendar', 'goals']);
  assert.deepEqual(legacy(['toString', '__proto__', 'accounts']), ['accounts', 'transactions']);
});

test('存過新設定以後不再看舊設定，壞掉的內容退回舊設定或預設', () => {
  const old = JSON.stringify(['home', 'accounts', 'goals']);
  assert.deepEqual(parseQuickNav(JSON.stringify(['invoices', 'planning']), old), ['invoices', 'planning']);
  assert.deepEqual(parseQuickNav('{broken', old), ['accounts', 'goals']);
  assert.deepEqual(parseQuickNav('{broken', '{broken'), DEFAULT_QUICK_NAV);
  assert.deepEqual(parseQuickNav(null, null), DEFAULT_QUICK_NAV);
});

test('每個使用者分開記，新舊設定用不同的鍵', () => {
  assert.notEqual(quickNavStorageKey('user-1'), quickNavStorageKey('user-2'));
  assert.notEqual(quickNavStorageKey('user-1'), legacyNavStorageKey('user-1'));
  assert.equal(legacyNavStorageKey(' user/1 '), 'assetpilot.primary-navigation.v1.user%2F1');
});
