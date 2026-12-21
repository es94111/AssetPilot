import assert from 'node:assert/strict';
import test from 'node:test';
import {
  DEFAULT_PRIMARY_NAV_IDS,
  PRIMARY_NAV_IDS,
  normalizePrimaryNavIds,
  parsePrimaryNavIds,
  primaryNavigationStorageKey,
} from '../../lib/navigationPreferences.ts';

test('primary navigation allows four distinct known destinations in saved order', () => {
  assert.deepEqual(
    normalizePrimaryNavIds(['reports', 'transactions', 'budget', 'accounts']),
    ['reports', 'transactions', 'budget', 'accounts'],
  );
});

test('default primary navigation preserves the existing home, bookkeeping, and stock entries', () => {
  assert.deepEqual(DEFAULT_PRIMARY_NAV_IDS, [
    'home',
    'transactions',
    'stocks',
  ]);
});

test('primary navigation rejects duplicates and unknown destinations without changing a shorter selection', () => {
  const result = normalizePrimaryNavIds(['accounts', 'future', 'accounts', 'reports']);

  assert.deepEqual(result, ['accounts', 'reports']);
  assert.equal(new Set(result).size, 2);
  assert.equal(result.every(id => PRIMARY_NAV_IDS.includes(id)), true);
});

test('primary navigation parser safely falls back and can be restored to its default', () => {
  assert.deepEqual(parsePrimaryNavIds('{broken'), [...DEFAULT_PRIMARY_NAV_IDS]);
  assert.deepEqual(parsePrimaryNavIds(JSON.stringify(['stocks'])), ['stocks']);
  assert.deepEqual(normalizePrimaryNavIds(['future']), [...DEFAULT_PRIMARY_NAV_IDS]);
});

test('primary navigation storage is separated by user', () => {
  assert.notEqual(primaryNavigationStorageKey('user-1'), primaryNavigationStorageKey('user-2'));
  assert.equal(primaryNavigationStorageKey(' user/1 '), 'assetpilot.primary-navigation.v1.user%2F1');
});

test('primary navigation can pin calendar and goals from the More directory', () => {
  assert.deepEqual(
    normalizePrimaryNavIds(['calendar', 'goals', 'reports', 'stocks']),
    ['calendar', 'goals', 'reports', 'stocks'],
  );
});
