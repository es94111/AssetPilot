import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../generated/design_tokens.dart';
import 'palette.dart';
import 'category_table.dart';

/// 分類的圖示與顏色，和網頁的 `lib/categoryStyle.ts` 規則相同，兩邊用
/// `shared/design/category-cases.json` 同一份案例測試。
@immutable
class ApCategoryStyle {
  const ApCategoryStyle(this.iconName, this.tone);

  /// Lucide 的名稱，例如 `egg-fried`。
  final String iconName;

  /// 1～10 是分類色，0 是「其他」。
  final int tone;

  IconData get icon => categoryIconData[iconName]!;

  Color color(ApPalette palette) =>
      tone == 0 ? palette.catOther : palette.categories[tone - 1];
}

/// [name] 分類名稱、[parent] 父分類名稱、[color] 資料庫存的色碼、
/// [kind] 是 `expense` 或 `income`。
ApCategoryStyle categoryStyle({
  required String name,
  String parent = '',
  String color = '',
  String kind = 'expense',
}) {
  final icon =
      _match(categoryIconWords, name) ??
      _match(categoryIconWords, parent) ??
      (kind == 'income' ? 'banknote' : 'tag');
  return ApCategoryStyle(icon, _tone(parent.isEmpty ? name : parent, color));
}

T? _match<T>(List<(T, List<String>)> table, String name) {
  if (name.isEmpty) return null;
  final text = name.toLowerCase();
  for (final (value, words) in table) {
    if (words.any(text.contains)) return value;
  }
  return null;
}

int _tone(String name, String color) {
  final hex = color.trim().toLowerCase();
  final valid = RegExp(r'^#[0-9a-f]{6}$').hasMatch(hex);
  final value = valid
      ? Color(0xFF000000 | int.parse(hex.substring(1), radix: 16))
      : null;
  if (value != null) {
    final exact = ApPalette.light.categories.indexOf(value);
    if (exact >= 0) return exact + 1;
  }
  if (value == null || categoryOldDefaults.contains(hex)) {
    final byName = _match(categoryToneWords, name);
    if (byName != null) return byName;
  }
  return value == null ? 0 : _nearest(value);
}

final _tones = ApPalette.light.categories.map(_oklch).toList(growable: false);

int _nearest(Color color) {
  final (lightness, chroma, hue) = _oklch(color);
  if (chroma < 0.03) return 0;
  var best = 0;
  var bestDistance = double.infinity;
  for (final (index, (l, _, h)) in _tones.indexed) {
    final turn = (hue - h).abs() % 360;
    final distance = math.min(turn, 360 - turn) + 40 * (lightness - l).abs();
    if (distance < bestDistance) {
      bestDistance = distance;
      best = index + 1;
    }
  }
  return best;
}

(double, double, double) _oklch(Color color) {
  double linear(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  final r = linear(color.r), g = linear(color.g), b = linear(color.b);
  double root(double x) => math.pow(x, 1 / 3).toDouble();
  final l = root(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final m = root(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final s = root(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  final lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
  final a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
  final bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
  return (
    lightness,
    math.sqrt(a * a + bb * bb),
    (math.atan2(bb, a) * 180 / math.pi + 360) % 360,
  );
}

/// 分類圖示的方塊：底是分類色 14% 混卡片色，圖示用分類色。裝飾用，不朗讀。
class ApCategoryBadge extends StatelessWidget {
  const ApCategoryBadge({
    super.key,
    required this.name,
    this.parent = '',
    this.color = '',
    this.kind = 'expense',
    this.small = false,
  });

  final String name;
  final String parent;
  final String color;
  final String kind;

  /// 32 見方，給窄的地方；一般是 40。
  final bool small;

  @override
  Widget build(BuildContext context) {
    final style = categoryStyle(
      name: name,
      parent: parent,
      color: color,
      kind: kind,
    );
    return ApIconBadge(
      icon: style.icon,
      color: style.color(context.ap),
      small: small,
    );
  }
}

/// 和分類圖示同樣形狀的方塊，圖示與顏色自己給，例如轉帳。
class ApIconBadge extends StatelessWidget {
  const ApIconBadge({
    super.key,
    required this.icon,
    this.color,
    this.small = false,
  });

  final IconData icon;
  final Color? color;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final palette = context.ap;
    final ink = color ?? palette.text2;
    final size = small ? 32.0 : 40.0;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Color.alphaBlend(ink.withValues(alpha: .14), palette.surface),
        borderRadius: BorderRadius.circular(small ? 10 : ApCorner.control),
      ),
      child: Icon(icon, size: small ? 18 : 22, color: ink),
    );
  }
}
