import '../../models.dart';

/// 小工具、Siri、捷徑帶入的分類名稱要對到哪個子分類。
///
/// 只負責找，找不到就回傳 null 讓使用者自己選，不猜一個存進去。

/// Android 小工具的分類捷徑：food、transport、shopping。[hour] 用來分早午晚餐。
Category? categoryForShortcut(
  String? value,
  List<Category> categories,
  int hour,
) {
  final shortcut = value?.trim().toLowerCase() ?? '';
  final parents = _parentNames[shortcut];
  if (parents == null) return null;
  final parent = _find(
    categories.where((c) => c.type == 'expense' && c.isParent),
    parents,
  );
  if (parent == null) return null;
  final children = categories
      .where((c) => c.type == 'expense' && c.parentId == parent.id)
      .toList();
  return _find(children, _childNames(shortcut, hour)) ?? children.firstOrNull;
}

/// Siri 說的分類名稱。先找子分類，再找父分類底下的第一個子分類。
Category? categoryForName(
  String? value,
  List<Category> categories,
  String type,
) {
  final name = value?.trim() ?? '';
  if (name.isEmpty) return null;
  final sameType = categories.where((c) => c.type == type);
  final direct = _find(sameType.where((c) => !c.isParent), [name]);
  if (direct != null) return direct;
  final parent = _find(sameType.where((c) => c.isParent), [name]);
  if (parent == null) return null;
  return sameType.where((c) => c.parentId == parent.id).firstOrNull;
}

const _parentNames = {
  'food': [
    '餐飲',
    '飲食',
    '食物',
    'food',
    'dining',
    'meal',
    'meals',
    'restaurant',
    'restaurants',
  ],
  'transport': [
    '交通',
    '交通費',
    'transport',
    'transportation',
    'transit',
    'commute',
  ],
  'shopping': ['購物', 'shopping', 'shop', '日用品', '生活用品'],
};

List<String> _childNames(String shortcut, int hour) => switch (shortcut) {
  'food' when hour >= 5 && hour < 11 => const [
    '早餐',
    '早午餐',
    'breakfast',
    'brunch',
    '餐飲',
    '飲食',
  ],
  'food' when hour >= 11 && hour < 16 => const [
    '午餐',
    '便當',
    'lunch',
    '餐飲',
    '飲食',
  ],
  'food' when hour >= 16 && hour < 22 => const ['晚餐', 'dinner', '餐飲', '飲食'],
  'food' => const ['飲料', '點心', '宵夜', 'drink', 'snack', '餐飲', '飲食'],
  'transport' => const ['大眾運輸', '捷運', '公車', '火車', '高鐵', 'transport', 'transit'],
  _ => const ['日用品', '生活用品', '購物', 'shopping', 'daily'],
};

/// 名稱完全相同的優先，其次是互相包含的。
Category? _find(Iterable<Category> categories, List<String> names) {
  final wanted = names.map(_normalize).where((name) => name.isNotEmpty).toSet();
  if (wanted.isEmpty) return null;
  for (final category in categories) {
    if (wanted.contains(_normalize(category.name))) return category;
  }
  for (final category in categories) {
    final name = _normalize(category.name);
    if (name.isEmpty) continue;
    if (wanted.any((w) => name.contains(w) || w.contains(name))) {
      return category;
    }
  }
  return null;
}

String _normalize(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'\s+'), '');
