import assert from 'node:assert/strict';
import test from 'node:test';
import { currencyName, currencyWord } from '../../lib/currencyName.ts';

test('幣別的名稱在前面，和 App 相同；台幣不寫「新台幣」', () => {
  assert.deepEqual(['TWD', 'USD', 'JPY', 'CNY', 'HKD', 'GBP', 'AUD'].map(currencyName), ['台幣 TWD', '美元 USD', '日圓 JPY', '人民幣 CNY', '港幣 HKD', '英鎊 GBP', '澳幣 AUD']);
  assert.equal(currencyName('ZZX'), 'ZZX');
  assert.equal(currencyWord('not-a-code'), null);
});
