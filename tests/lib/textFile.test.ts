// tests/lib/textFile.test.ts — 匯入的檔案不一定是 UTF-8
import assert from 'node:assert/strict';
import test from 'node:test';
import { parseCsv } from '../../lib/csvRows.ts';
import { decodeText } from '../../lib/textFile.ts';

const want = [{ 日期: '2026/1/2', 類型: '支出', 備註: '許功蓋' }]; // 這三個字的第二個位元組是反斜線
const bytes = (hex: string) => new Uint8Array(Buffer.from(hex.replaceAll(' ', ''), 'hex'));
const big5 = bytes('a4e9b4c1 2c c3feabac 2c b3c6b5f9 0d0a') // 日期,類型,備註
  .reduce<number[]>((all, b) => [...all, b], [])
  .concat([...Buffer.from('2026/1/2,'), ...bytes('a4e4a558'), 0x2c, ...bytes('b35c a55c bb5c'), 13, 10]);
const text = '日期,類型,備註\r\n2026/1/2,支出,許功蓋\r\n';

test('試算表另存的 Big5、UTF-8 與 UTF-16 都讀得懂', () => {
  assert.deepEqual(parseCsv(decodeText(new Uint8Array(big5))), want);
  assert.deepEqual(parseCsv(decodeText(Buffer.from(text))), want);
  assert.deepEqual(parseCsv(decodeText(Buffer.from('\ufeff' + text))), want);
  assert.deepEqual(parseCsv(decodeText(Buffer.from('\ufeff' + text.replaceAll(',', '\t'), 'utf16le'))), want);
});

test('UTF-8 檔案裡有幾個壞掉的位元組時，其他內容照常', () => {
  const damaged = Buffer.concat([Buffer.from(text), Buffer.from([0xe4, 0xb8]), Buffer.from('午餐 👨‍👩‍👧')]);
  assert.match(decodeText(damaged), /^日期,類型,備註[\s\S]*午餐 👨‍👩‍👧$/);
});
