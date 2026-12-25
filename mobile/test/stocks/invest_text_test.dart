// 投資區用到的文字都要存在。少一條時畫面會直接寫出鍵的名稱。
import 'dart:io';

import 'package:assetpilot/screens/stocks/invest_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('文字都有', () {
    final used = RegExp(r"investText\(\s*'(\w+)'");
    final names = {
      for (final file in Directory('lib/screens/stocks').listSync())
        if (file is File)
          for (final m in used.allMatches(file.readAsStringSync())) m[1]!,
      for (var day = 1; day <= 7; day++) 'Weekday$day',
      for (final part in ['Profit', 'Realized', 'Dividend']) ...[
        part,
        '${part}Hint',
      ],
    };
    expect(names.length, greaterThan(100));
    expect([
      for (final name in names)
        if (investText(name).startsWith('uiApp')) name,
    ], isEmpty);
  });
}
