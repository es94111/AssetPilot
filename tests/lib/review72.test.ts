// tests/lib/review72.test.ts — 第二批新頁面的審查：每一個測試證明一個問題，修好以前會失敗。
import assert from 'node:assert/strict';
import test from 'node:test';

import { parseCsv } from '../../lib/csvRows.ts';

test('匯入檔有兩個同名的欄位時，兩欄的內容都要留著，不能默默只剩後面那一欄', () => {
  const [row] = parseCsv('日期,類型,金額,備註,備註\n2026-01-02,支出,5,全聯,發票已兌\n');
  assert.ok(Object.values(row).includes('全聯'), `前面的「備註」不見了：${JSON.stringify(row)}`);
});
