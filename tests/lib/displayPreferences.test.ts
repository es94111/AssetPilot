import assert from 'node:assert/strict';
import test from 'node:test';
import vm from 'node:vm';
import { displayPreferencesInitScript } from '@/lib/displayPreferencesScript';

function run(stored: Record<string, string> | null) {
  const dataset: Record<string, string> = {};
  vm.runInNewContext(displayPreferencesInitScript, {
    document: { documentElement: { dataset } },
    localStorage: {
      getItem(key: string) {
        if (!stored) throw new Error('blocked');
        return stored[key] ?? null;
      },
    },
  });
  return dataset;
}

test('第一次畫面前就把設定寫到根元素', () => {
  assert.deepEqual(run({ 'assetpilot.hide-amounts': '1', 'assetpilot.gain-color': 'green' }), {
    amounts: 'hidden',
    gain: 'green',
  });
});

test('沒有設定或瀏覽器不給讀時用預設', () => {
  assert.deepEqual(run({}), {});
  assert.deepEqual(run({ 'assetpilot.hide-amounts': '0', 'assetpilot.gain-color': 'red' }), {});
  assert.deepEqual(run(null), {});
});
