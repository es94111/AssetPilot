// 和網頁的 tests/lib/csvRows.test.ts、textFile.test.ts 同一組例子。
import 'dart:convert';
import 'dart:typed_data';

import 'package:assetpilot/screens/transfer/csv_rows.dart';
import 'package:assetpilot/screens/transfer/text_file.dart';
import 'package:flutter_test/flutter_test.dart';

List<Map<String, String>> parse(String text) => readCsv(text).rows;

void main() {
  test('舊版匯出的檔案只加過一個單引號，照樣還原', () {
    expect(parse("備註\r\n'=1+1\r\n'+886\r\n"), [
      {'備註': '=1+1'},
      {'備註': '+886'},
    ]);
  });

  test('列比標題短時補空白，多的欄位忽略', () {
    expect(parse('\uFEFFa,b\n1\n2,3,4\n\n'), [
      {'a': '1', 'b': ''},
      {'a': '2', 'b': '3'},
    ]);
  });

  test('分號與 Tab 分隔的檔案自動判斷', () {
    for (final mark in [',', ';', '\t']) {
      String line(List<String> cells) => '${cells.join(mark)}\r\n';
      expect(
        parse(
          '\uFEFF\r\n${line(['日期', '類型', '金額', '備註'])}'
          '${line(['2026/1/2', '支出', '5', '"a, b; c"'])}',
        ),
        [
          {'日期': '2026/1/2', '類型': '支出', '金額': '5', '備註': 'a, b; c'},
        ],
        reason: jsonEncode(mark),
      );
    }
    // 標題加了引號、裡面有別的分隔符號時不算。只有一欄時當成逗號。
    expect(parse('"a;b;c","d"\n1,2\n'), [
      {'a;b;c': '1', 'd': '2'},
    ]);
    expect(parse('備註\n一;二\n'), [
      {'備註': '一;二'},
    ]);
  });

  test('BOM、CRLF、標題前後空白與全部加引號', () {
    expect(
      parse(
        '\uFEFF"日期"," 類型 ","金額","備註"\r\n"2026/1/2","支出"," 5 ","a, b"\r\n\r\n',
      ),
      [
        {'日期': '2026/1/2', '類型': '支出', '金額': '5', '備註': 'a, b'},
      ],
    );
  });

  test('只有一格最前面的引號才算開頭，內容裡的引號不會吃掉後面幾列', () {
    List<String?> notes(String note) => [
      for (final row in parse('日期,備註\n1,$note\n2,早餐\n3,午餐\n')) row['備註'],
    ];
    expect(notes('24" 螢幕'), ['24" 螢幕', '早餐', '午餐']);
    expect(notes('螢幕 24"'), ['螢幕 24"', '早餐', '午餐']);
    expect(notes('"他說""好"""'), ['他說"好"', '早餐', '午餐']);
    expect(notes('"上\n下"'), ['上\n下', '早餐', '午餐']);
  });

  test('引號沒有關起來時說得出第幾列', () {
    expect(readCsv('日期,備註\n1,好\n2,"24 吋\n3,午餐\n').broken, 3);
    // 關到下一列的引號。
    expect(readCsv('日期,備註\n1,"24 吋\n2,"30 吋\n3,午餐\n').broken, 2);
    expect(readCsv('日期,"備註\n1,好\n').broken, 1);
    expect(readCsv('日期,備註\n1,"好" \n').broken, 0);
  });

  test('同名的欄位都留著，後面的加編號', () {
    final file = readCsv('備註,備註,備註 (2),備註\n甲,乙,丙,丁\n');
    expect(file.names, ['備註', '備註 (3)', '備註 (2)', '備註 (4)']);
    expect(file.renamed, ['備註 (3)', '備註 (4)']);
    expect(file.rows.single.values, ['甲', '乙', '丙', '丁']);
  });

  test('標題少寫一欄時當成沒有名字的欄，只有少數列多出來才是錯開', () {
    final all = readCsv('日期,備註\n1,甲,A\n2,乙,B\n');
    expect(all.names, ['日期', '備註', '#3']);
    expect(all.extra, isEmpty);
    expect(all.rows[1]['#3'], 'B');
    expect(readCsv('日期,備註,\n1,甲,\n2,乙,多的\n3,丙,\n').extra, [3]);
    expect(readCsv('日期,備註\n1,甲,,\n2,乙\n').extra, isEmpty);
  });

  group('不一定是 UTF-8', () {
    const text = '日期,類型,備註\r\n2026/1/2,支出,許功蓋\r\n';
    // 許功蓋的第二個位元組是反斜線。
    const want = [
      {'日期': '2026/1/2', '類型': '支出', '備註': '許功蓋'},
    ];
    Uint8List hex(String text) => Uint8List.fromList([
      for (var i = 0; i < text.length; i += 2)
        int.parse(text.substring(i, i + 2), radix: 16),
    ]);

    test('試算表另存的 Big5、UTF-8 與 UTF-16 都讀得懂', () {
      final big5 = Uint8List.fromList([
        ...hex('a4e9b4c12cc3feabac2cb3c6b5f90d0a'),
        ...utf8.encode('2026/1/2,'),
        ...hex('a4e4a558'),
        0x2C,
        ...hex('b35ca55cbb5c'),
        13,
        10,
      ]);
      expect(parse(decodeText(big5)), want);
      expect(parse(decodeText(utf8.encode(text))), want);
      expect(parse(decodeText(utf8.encode('\uFEFF$text'))), want);
      final tabs = '\uFEFF${text.replaceAll(',', '\t')}'.codeUnits;
      expect(
        parse(
          decodeText(
            Uint8List.fromList([
              for (final unit in tabs) ...[unit & 0xFF, unit >> 8],
            ]),
          ),
        ),
        want,
      );
      expect(
        parse(
          decodeText(
            Uint8List.fromList([
              for (final unit in tabs) ...[unit >> 8, unit & 0xFF],
            ]),
          ),
        ),
        want,
      );
    });

    test('UTF-8 檔案裡有幾個壞掉的位元組時，其他內容照常', () {
      final damaged = Uint8List.fromList([
        ...utf8.encode(text),
        0xE4,
        0xB8,
        ...utf8.encode('午餐 👨‍👩‍👧'),
      ]);
      final read = decodeText(damaged);
      expect(read, startsWith('日期,類型,備註'));
      expect(read, endsWith('午餐 👨‍👩‍👧'));
    });

    test('Big5 的常用字、次常用字、符號和倚天外字都對', () {
      expect(
        decodeText(hex('a440a441c940f9d5a141a3bdf9d6f9d7f9d8f9d9f9daf9dbf9dc')),
        '一乙乂龘，ˊ碁銹裏墻恒粧嫺',
      );
      // 後一個位元組壞掉時，後面的逗號還在。
      expect(decodeText(hex('a440a42ca441a440')), '一\uFFFD,乙一');
    });
  });
}
