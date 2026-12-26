// 和網頁共用的案例（../shared/design/*.json）：同一筆資料，兩邊顯示要一樣。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:assetpilot/format.dart';
import 'package:assetpilot/ui/category_style.dart';
import 'package:assetpilot/ui/category_table.dart';
import 'package:assetpilot/ui/charts/chart_scale.dart';
import 'package:assetpilot/ui/charts/chart_theme.dart';
import 'package:assetpilot/ui/money_format.dart';
import 'package:assetpilot/ui/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

dynamic _read(String name) =>
    jsonDecode(File('../shared/design/$name').readAsStringSync());

void main() {
  test('金額寫法和網頁相同', () {
    final cases = _read('money-cases.json') as Map<String, dynamic>;
    ApSign sign(Map<String, dynamic> o) =>
        ApSign.values.byName(o['sign'] as String? ?? 'auto');
    for (final [num value, Map<String, dynamic> o, String expected]
        in cases['formatMoney'] as List) {
      expect(
        formatMoney(
          value,
          currency: o['currency'] as String? ?? 'TWD',
          sign: sign(o),
          symbol: o['symbol'] as bool? ?? false,
        ),
        expected,
        reason: 'formatMoney($value, $o)',
      );
    }
    for (final [num value, Map<String, dynamic> o, String expected]
        in cases['formatTiny'] as List) {
      final currency = o['currency'] as String? ?? 'TWD';
      expect(
        formatTiny(value, currency: currency),
        expected,
        reason: 'formatTiny($value, $o)',
      );
      expect(ApNumberStyle.money(currency: currency).full(value), expected);
    }
    for (final (name, format) in [
      ('formatShort', (num v) => formatShort(v)),
      ('formatPrice', formatPrice),
      ('formatPercent', formatPercent),
    ]) {
      final rows = cases[name] as List;
      expect(rows, isNotEmpty);
      for (final [num value, String expected] in rows) {
        expect(format(value), expected, reason: '$name($value)');
      }
    }
  });

  test('長條圖的刻度和網頁相同，最高的長條不超出最上面那一條線', () {
    final cases = _read('tick-cases.json') as List;
    expect(cases, isNotEmpty);
    for (final Map<String, dynamic> c in cases) {
      final (low, high) = (c['low'] as num, c['high'] as num);
      final ticks = wholeTicks(
        low,
        high,
        count: c['count'] as int,
        zero: c['zero'] as bool,
        integer: c['integer'] as bool,
      );
      expect(ticks, c['ticks'], reason: '$low～$high');
      expect(ticks.last, greaterThanOrEqualTo(high));
    }
  });

  test('分類的圖示與顏色和網頁相同', () {
    final cases = _read('category-cases.json') as List;
    expect(cases, isNotEmpty);
    for (final Map<String, dynamic> c in cases) {
      final style = categoryStyle(
        name: c['name'] as String,
        parent: c['parent'] as String? ?? '',
        color: c['color'] as String? ?? '',
        kind: c['kind'] as String? ?? 'expense',
      );
      expect(
        (style.iconName, style.tone),
        (c['icon'], c['tone']),
        reason: '$c',
      );
      expect(style.icon, isNotNull);
    }
  });

  test('App 內建的分類表和 categories.json 一致', () {
    final source = _read('categories.json') as Map<String, dynamic>;
    String rows(List<(Object, List<String>)> table) => jsonEncode([
      for (final (value, words) in table) [value, words],
    ]);
    expect(
      rows(categoryIconWords),
      jsonEncode([
        for (final r in source['icons']) [r['icon'], r['words']],
      ]),
    );
    expect(
      rows(categoryToneWords),
      jsonEncode([
        for (final r in source['tones']) [r['tone'], r['words']],
      ]),
    );
    expect(categoryOldDefaults.toList(), source['oldDefaults']);
    for (final r in source['icons'] as List) {
      expect(categoryIconData, contains(r['icon']));
    }
  });

  test('隱藏金額會記住，而且不影響桌面小工具用的數字', () async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => setAmountsHidden(false));
    await setAmountsHidden(true);
    expect([twd(1234), signed(-5)], [hiddenAmount, hiddenAmount]);
    expect(plainTwd(1234), contains('1,234'));

    final saved = await SharedPreferences.getInstance();
    expect(saved.getKeys(), {'assetpilot.hide-amounts.v1'});
    await loadUiPreferences();
    expect(amountsHidden.value, isTrue);
  });

  test('漲跌顏色會記住，預設紅漲', () async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => setGainColor(ApGainColor.red));
    await loadUiPreferences();
    expect(gainColor.value, ApGainColor.red);
    await setGainColor(ApGainColor.green);
    await loadUiPreferences();
    expect(gainColor.value, ApGainColor.green);
  });
}
