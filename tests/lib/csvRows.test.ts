// 匯出的 CSV 由網頁解析後，每一格都要和原本相同。
// 執行方式：node --experimental-transform-types --import ./tests/setup/register.mjs tests/lib/csvRows.test.ts
import assert from 'node:assert/strict';
import test from 'node:test';

import { parseCsv, readCsv } from '../../lib/csvRows.ts';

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

test('只有一格最前面的引號才算開頭，內容裡的引號不會吃掉後面幾列', () => {
  const notes = (note: string) => parseCsv(`日期,備註\n1,${note}\n2,早餐\n3,午餐\n`).map((row) => row['備註']);
  assert.deepEqual(notes('24" 螢幕'), ['24" 螢幕', '早餐', '午餐']);
  assert.deepEqual(notes('螢幕 24"'), ['螢幕 24"', '早餐', '午餐']);
  assert.deepEqual(notes('"他說""好"""'), ['他說"好"', '早餐', '午餐']);
  assert.deepEqual(notes('"上\n下"'), ['上\n下', '早餐', '午餐']);
});

test('引號沒有關起來時說得出第幾列', () => {
  assert.equal(readCsv('日期,備註\n1,好\n2,"24 吋\n3,午餐\n').broken, 3);
  assert.equal(readCsv('日期,備註\n1,"24 吋\n2,"30 吋\n3,午餐\n').broken, 2); // 關到下一列的引號
  assert.equal(readCsv('日期,"備註\n1,好\n').broken, 1);
  assert.equal(readCsv('日期,備註\n1,"好" \n').broken, 0);
});

test('同名的欄位都留著，後面的加編號', () => {
  const { names, renamed, rows } = readCsv('備註,備註,備註 (2),備註\n甲,乙,丙,丁\n');
  assert.deepEqual(names, ['備註', '備註 (3)', '備註 (2)', '備註 (4)']);
  assert.deepEqual(renamed, ['備註 (3)', '備註 (4)']);
  assert.deepEqual(Object.values(rows[0]), ['甲', '乙', '丙', '丁']);
});

test('標題少寫一欄時當成沒有名字的欄，只有少數列多出來才是錯開', () => {
  const all = readCsv('日期,備註\n1,甲,A\n2,乙,B\n');
  assert.deepEqual([all.names, all.extra, all.rows[1]['#3']], [['日期', '備註', '#3'], [], 'B']);
  assert.deepEqual(readCsv('日期,備註,\n1,甲,\n2,乙,多的\n3,丙,\n').extra, [3]);
  assert.deepEqual(readCsv('日期,備註\n1,甲,,\n2,乙\n').extra, []);
});
