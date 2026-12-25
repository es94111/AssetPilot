import assert from 'node:assert/strict';
import test from 'node:test';
import { axisLabels, formatValue } from '../../components/charts/format.ts';

test('座標文字：縮寫會不準時整組改寫完整數字', () => {
  assert.deepEqual(axisLabels([0, 5000, 10000, 15000]), ['0', '5,000', '1 萬', '1.5 萬']);
  assert.deepEqual(axisLabels([10000, 12500, 15000]), ['10,000', '12,500', '15,000'], '1.25 萬不能寫成 1.3 萬');
  assert.deepEqual(axisLabels([800_000_000, 1_000_000_000]), ['8 億', '10 億']);
  assert.deepEqual(axisLabels([-20000, 0]), ['−2 萬', '0']);
  assert.deepEqual(axisLabels([-10, 0, 10], 'percent'), ['−10%', '0%', '10%']); assert.deepEqual(axisLabels([0, 2.5], 'percent'), ['0.0%', '2.5%']);
  assert.deepEqual(axisLabels([1200, 1400], 'price'), ['1,200', '1,400']);
  assert.deepEqual([formatValue(24.45, 'percent'), formatValue(-3.8, 'percent'), formatValue(0, 'percent'), formatValue(68.4, 'price')], ['+24.45%', '−3.80%', '0.00%', '68.40']);
});
