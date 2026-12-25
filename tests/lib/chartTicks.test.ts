import assert from 'node:assert/strict';
import test from 'node:test';
import { niceTicks } from '../../lib/chartScale.ts';
import cases from '@/shared/design/tick-cases.json';

test('長條圖的刻度和 App 相同，最高的長條不超出最上面那一條線', () => {
  for (const { low, high, count, zero, integer, ticks } of cases) {
    assert.deepEqual(niceTicks(low, high, { count, zero, integer }), ticks, `${low}～${high}`);
    assert.ok(ticks[0] <= low && ticks[ticks.length - 1] >= high);
  }
});
