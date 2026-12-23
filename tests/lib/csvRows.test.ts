// 匯出的 CSV 由網頁解析後，每一格都要和原本相同。
// 執行方式：node --experimental-transform-types --import ./tests/setup/register.mjs tests/lib/csvRows.test.ts
import assert from 'node:assert/strict';
import test from 'node:test';

import { buildCsv } from '../../lib/auditHelpers.ts';
import { parseCsv } from '../../lib/csvRows.ts';

test('匯出再匯入，內容不變', () => {
  const notes = [
    '-5', '-1.50', '-1e5', '+886', '=HYPERLINK("http://x","y")', '@evan', '-- 備註', 'a,b', '他說 "好"', '"', '",",',
    '第一行\n第二行', 'a\n\nb', '👨‍👩‍👧 🇹🇼', '（全形）＝１２３，', '0', '[]', "'70s", "it's", '\\n \\t C:\\', "'=1+1", "'-5", "''=1", "'''@x", '\t=1+1', '\n-x', "'\t=1", "'", "''", '',
  ];
  assert.deepEqual(parseCsv(buildCsv(['備註', '序號'], notes.map((note, i) => [note, i]))),
    notes.map((note, i) => ({ 備註: note, 序號: String(i) })));
});

test('舊版匯出的檔案只加過一個單引號，照樣還原', () => {
  assert.deepEqual(parseCsv("備註\r\n'=1+1\r\n'+886\r\n"), [{ 備註: '=1+1' }, { 備註: '+886' }]);
});

test('列比標題短時補空白，多的欄位忽略', () => {
  assert.deepEqual(parseCsv('\uFEFFa,b\n1\n2,3,4\n\n'), [{ a: '1', b: '' }, { a: '2', b: '3' }]);
});

test('分號與 Tab 分隔的檔案自動判斷', () => {
  const want = [{ 日期: '2026/1/2', 類型: '支出', 金額: '5', 備註: 'a, b; c' }];
  for (const mark of [',', ';', '\t']) {
    const line = (...cells: string[]) => cells.join(mark) + '\r\n';
    assert.deepEqual(parseCsv('\uFEFF\r\n' + line('日期', '類型', '金額', '備註') + line('2026/1/2', '支出', '5', '"a, b; c"')), want, JSON.stringify(mark));
  }
  // 標題加了引號、裡面有別的分隔符號時不算。只有一欄時當成逗號。
  assert.deepEqual(parseCsv('"a;b;c","d"\n1,2\n'), [{ 'a;b;c': '1', d: '2' }]);
  assert.deepEqual(parseCsv('備註\n一;二\n'), [{ 備註: '一;二' }]);
});

test('BOM、CRLF、標題前後空白與全部加引號', () => {
  assert.deepEqual(parseCsv('\uFEFF"日期"," 類型 ","金額","備註"\r\n"2026/1/2","支出"," 5 ","a, b"\r\n\r\n'),
    [{ 日期: '2026/1/2', 類型: '支出', 金額: '5', 備註: 'a, b' }]);
});
