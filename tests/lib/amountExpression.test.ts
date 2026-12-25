// tests/lib/amountExpression.test.ts — 記一筆的金額算式，規則和手機 App 相同
import assert from 'node:assert/strict';
import test from 'node:test';
import {
  amountFromNumber, currencyDecimals, editAmount, eraseBefore, evaluateAmount, formatAmount, normalizeAmount, subtractAmount,
} from '@/lib/amountExpression';

const result = (expression: string, currency: string) => {
  const { status, text, rounded } = evaluateAmount(expression, currencyDecimals(currency));
  return status === 'ok' ? `${rounded ? '≈' : ''}${text}` : status;
};

for (const [expression, currency, expected] of [
  ['120', 'TWD', '120'],
  ['85+35', 'TWD', '120'],
  // 沒有浮點誤差
  ['0.1+0.2', 'USD', '0.30'],
  ['1.1*3', 'USD', '3.30'],
  ['4.35*100', 'USD', '435'],
  ['1.005*100', 'USD', '100.50'],
  ['999999999.99+0.01', 'USD', '1000000000'],
  // 只在最後四捨五入一次
  ['100/3', 'TWD', '≈33'],
  ['200/3', 'TWD', '≈67'],
  ['100/3', 'USD', '≈33.33'],
  ['100/3*3', 'TWD', '100'],
  ['100/3+100/3+100/3', 'TWD', '100'],
  ['5/2', 'TWD', '≈3'],
  ['1/200', 'USD', '≈0.01'],
  // 先乘除後加減
  ['100+20*3', 'TWD', '160'],
  ['100-20/4', 'TWD', '95'],
  // 只有加減時，看到多少就存多少
  ['12.5', 'TWD', '12.5'],
  ['12.5+0.25', 'TWD', '12.75'],
  ['0.12345678', 'USD', '0.12345678'],
  // 還沒打完
  ['85+', 'TWD', '85'],
  ['85*', 'TWD', '85'],
  ['12.', 'USD', '12'],
  // 九位數
  ['123456789', 'TWD', '123456789'],
  ['999999999999', 'TWD', '999999999999'],
  ['999999999999+1', 'TWD', 'tooBig'],
  ['999999999999*999999999999', 'TWD', 'tooBig'],
  // 不能存的
  ['', 'TWD', 'empty'],
  ['0', 'TWD', 'notPositive'],
  ['50-80', 'TWD', 'notPositive'],
  ['1/3', 'TWD', 'notPositive'],
  ['100/0', 'TWD', 'divideByZero'],
] as const) {
  test(`${expression || '(空)'} ${currency} = ${expected}`, () => assert.equal(result(expression, currency), expected));
}

test('送出的數字轉成 number 再寫回文字，還是同一個金額', () => {
  for (const text of ['0.3', '435', '1234567.89', '999999999999', '999999999.99']) assert.equal(String(Number(text)), text);
});

test('整理輸入：全形、千分位、貼上的文字、連按符號', () => {
  assert.equal(normalizeAmount('８５＋３５'), '85+35');
  assert.equal(normalizeAmount('NT$ 1,234'), '1234');
  assert.equal(normalizeAmount('85+*2'), '85×2');
  assert.equal(normalizeAmount('+5'), '5');
  assert.equal(normalizeAmount('007'), '7');
  assert.equal(normalizeAmount('.5'), '0.5');
  assert.equal(normalizeAmount('1.2.3'), '1.23');
  assert.equal(normalizeAmount('12.+3'), '12+3');
  assert.equal(normalizeAmount('1234567890123'), '123456789012');
  assert.equal(normalizeAmount('ㄅ1ㄆ'), '1');
});

test('千分位', () => {
  assert.equal(formatAmount('1200+350'), '1,200 + 350');
  assert.equal(formatAmount('123456789'), '123,456,789');
  assert.equal(formatAmount('1234.5678'), '1,234.5678');
  assert.equal(formatAmount('85+'), '85 +');
  assert.equal(formatAmount(''), '');
});

test('在中間改字，游標留在原來的字後面', () => {
  assert.deepEqual(editAmount('1234', 4), { expression: '1234', text: '1,234', caret: 5 });
  // 1,234 的 1 後面打 9
  assert.deepEqual(editAmount('19,234', 2), { expression: '19234', text: '19,234', caret: 2 });
  // 1,|234 前面打 5：51,234
  assert.deepEqual(editAmount('51,234', 1), { expression: '51234', text: '51,234', caret: 1 });
  // 85 + 35 的 8 後面打 0
  assert.deepEqual(editAmount('805 + 35', 2), { expression: '805+35', text: '805 + 35', caret: 2 });
  assert.deepEqual(editAmount('85+', 3), { expression: '85+', text: '85 +', caret: 4 });
});

test('退格不會卡在逗號或空格', () => {
  assert.deepEqual(eraseBefore('1,234', 2, 2), { text: '234', caret: 0 });
  assert.deepEqual(eraseBefore('85 + 35', 5, 5), { text: '85 35', caret: 3 });
  assert.deepEqual(eraseBefore('85 + 35', 7, 7), { text: '85 + 3', caret: 6 });
  assert.deepEqual(eraseBefore('1,234', 0, 5), { text: '', caret: 0 });
  assert.deepEqual(eraseBefore('', 0, 0), { text: '', caret: 0 });
});

test('轉出後的餘額沒有浮點誤差', () => {
  assert.equal(subtractAmount(0.3, '0.1'), 0.2);
  assert.equal(subtractAmount(100, '33.33'), 66.67);
  assert.equal(subtractAmount(50, '80'), -30);
  assert.equal(subtractAmount(-1247.78, '0.22'), -1248);
});

test('既有交易的金額帶進表單', () => {
  assert.equal(amountFromNumber(120), '120');
  assert.equal(amountFromNumber(100), '100');
  assert.equal(amountFromNumber('12.50'), '12.5');
  assert.equal(amountFromNumber(0.0000005), '0.0000005');
  assert.equal(amountFromNumber(null), '');
  assert.equal(amountFromNumber('abc'), '');
});
