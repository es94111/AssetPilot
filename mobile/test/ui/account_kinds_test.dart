// 帳戶種類的分組、圖示與顏色和網頁共用（../shared/design/account-kinds.json）。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/generated/account_kinds.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('帳戶種類的分組、圖示與顏色和網頁相同', () {
    final cases = jsonDecode(
      File('../shared/design/account-kind-cases.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final kinds = cases['kinds'] as List;
    expect(kinds, isNotEmpty);
    for (final Map<String, dynamic> c in kinds) {
      final kind = accountKindOf(c['category'] as String);
      expect(
        (kind.group, kind.iconName, kind.tone),
        (c['group'], c['icon'], c['tone']),
        reason: '$c',
      );
      expect(accountGroupIds, contains(kind.group));
    }
  });
}
