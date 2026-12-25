// 圖表共用的顏色、字型與數字寫法。
import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import '../money_format.dart';
import '../palette.dart';

/// 指定底下的圖表用哪一組顏色。沒有放的話，用目前主題的顏色（包含漲跌顏色對調）。
class ApChartTheme extends InheritedWidget {
  const ApChartTheme({super.key, required this.palette, required super.child});

  final ApPalette palette;

  static ApPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ApChartTheme>()?.palette ??
      context.ap;

  @override
  bool updateShouldNotify(ApChartTheme old) => old.palette != palette;
}

/// 用 App 目前的字型（Barlow 與 Noto Sans TC）套上字級與顏色。
TextStyle chartText(
  BuildContext context,
  TextStyle type,
  Color color, [
  FontWeight? weight,
]) {
  final base = DefaultTextStyle.of(context).style;
  return type.copyWith(
    inherit: false,
    color: color,
    fontWeight: weight,
    fontFamily: base.fontFamily,
    fontFamilyFallback: base.fontFamilyFallback,
    textBaseline: TextBaseline.alphabetic,
    decoration: TextDecoration.none,
    // 中文和數字之間的空格稍微加寬，和設計稿一樣
    wordSpacing: type.fontSize! * 0.07,
  );
}

/// 使用者開了「減少動態效果」。
bool chartReduceMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context);

/// 字級放大時，圖的高度也跟著長一點，標籤才有地方放。
double chartTextScale(BuildContext context) =>
    (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(1.0, 2.5);

/// 數字要怎麼寫。座標寫短的，讀數寫完整的。
@immutable
class ApNumberStyle {
  const ApNumberStyle._(this._kind, this.currency);

  /// 金額，預設台幣。座標寫「12.5 萬」，讀數寫「125,000」。
  const ApNumberStyle.money({String currency = 'TWD'}) : this._(0, currency);

  /// 每股價格。
  static const price = ApNumberStyle._(1, 'TWD');

  /// 報酬率，值是 12.3 就寫 +12.30%。
  static const percent = ApNumberStyle._(2, 'TWD');

  final int _kind;
  final String currency;

  /// 座標旁的短寫法。
  String axis(num v) => switch (_kind) {
    0 =>
      currency == 'TWD' || v.abs() >= 10000
          ? formatShort(v)
          : formatMoney(v).replaceAll('.00', ''),
    1 => formatPrice(v),
    _ => '${v < 0 ? '\u2212' : ''}${_plain(v.abs())}%',
  };

  /// 整條軸的文字，和網頁的 `axisLabels` 相同：縮寫後會不準（例如 1.25 萬變成
  /// 1.3 萬）時，整組改寫完整數字。
  List<String> axisLabels(List<double> ticks) {
    final exact = ticks.every((v) {
      final size = v.abs();
      return size < 10000 ||
          (size < 100000000 ? size % 1000 == 0 : size % 1000000 == 0);
    });
    return [
      for (final v in ticks)
        _kind == 0 && !exact ? formatMoney(v).replaceAll('.00', '') : axis(v),
    ];
  }

  /// 金額只有整數的幣別，刻度不能出現 0.5 元。
  bool get whole => _kind == 0 && currency == 'TWD';

  /// 讀數與報讀用的完整寫法。
  String full(num v) => switch (_kind) {
    0 => formatMoney(v, currency: currency),
    1 => formatPrice(v),
    _ =>
      '${v < 0
          ? '\u2212'
          : v > 0
          ? '+'
          : ''}${formatPercent(v)}',
  };

  static String _plain(num v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

  @override
  bool operator ==(Object other) =>
      other is ApNumberStyle &&
      other._kind == _kind &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(_kind, currency);
}

const _week = '一二三四五六日';

/// `12/8 週二`
String chartDay(DateTime d) => '${d.month}/${d.day} 週${_week[d.weekday - 1]}';

/// `2026 年 8 月`
String chartMonth(DateTime d) => '${d.year} 年 ${d.month} 月';

/// 報讀用的完整日期：`2026 年 12 月 8 日`
String chartFullDay(DateTime d) => '${chartMonth(d)} ${d.day} 日';
