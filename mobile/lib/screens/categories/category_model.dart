import '../../models.dart';
import '../../ui/category_table.dart' show categoryOldDefaults;
import '../../ui/ui.dart';

/// 分類頁的規則，和網頁的 `components/features/categories/model.ts` 相同。

/// 一個父分類和它底下的子分類。
typedef CategoryGroup = ({Category parent, List<Category> children});

/// 完全沒有色相，圖示才會歸到「其他」那個灰色。
const greyColor = '#808080';

/// 資料庫沒有存顏色時，`Category.fromJson` 給的顏色。
const missingColor = '#888888';

/// 舊的預設色。圖示看到它時依名稱決定顏色，所以拿來當「自動」。
const autoColor = '#94a3b8';

String _hex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// 可以選的分類色，存淺色的色碼，深色主題會自己換。
final swatches = [
  for (final color in ApPalette.light.categories) _hex(color.toARGB32()),
];

/// 存著的顏色在選色盤裡是哪一格。
enum SwatchKind { auto, grey, listed, custom }

/// 自己調過的舊顏色是 [SwatchKind.custom]，不會被改掉。
SwatchKind swatchKind(String stored) {
  final hex = stored.toLowerCase();
  if (!RegExp(r'^#[0-9a-f]{6}$').hasMatch(hex) ||
      hex == missingColor ||
      categoryOldDefaults.contains(hex)) {
    return SwatchKind.auto;
  }
  if (hex == greyColor) return SwatchKind.grey;
  return swatches.contains(hex) ? SwatchKind.listed : SwatchKind.custom;
}

/// 依伺服器的順序分組。父分類不見的子分類自己放在最上層，不能因此消失。
List<CategoryGroup> groupCategories(List<Category> all, String kind) {
  final mine = [
    for (final category in all)
      if (category.type == kind) category,
  ];
  final ids = {for (final category in mine) category.id};
  return [
    for (final parent in mine)
      if (parent.isParent || !ids.contains(parent.parentId))
        (
          parent: parent,
          children: [
            for (final child in mine)
              if (child.parentId == parent.id) child,
          ],
        ),
  ];
}

/// 父分類符合就整組留著，子分類符合時只留那幾個。
List<CategoryGroup> searchGroups(List<CategoryGroup> groups, String keyword) {
  final word = keyword.trim().toLowerCase();
  bool hit(Category category) => category.name.toLowerCase().contains(word);
  if (word.isEmpty) return groups;
  return [
    for (final group in groups)
      if (hit(group.parent))
        group
      else if (group.children.any(hit))
        (parent: group.parent, children: group.children.where(hit).toList()),
  ];
}

/// 同一層、同一種收支不能同名，和伺服器的規則相同。
bool nameTaken(
  List<Category> all, {
  required String id,
  required String name,
  required String type,
  required String parentId,
}) => all.any(
  (other) =>
      other.id != id &&
      other.type == type &&
      other.parentId == parentId &&
      other.name == name.trim(),
);

/// 自己加上底下的子分類。
List<Category> withChildren(List<Category> all, Category category) => [
  category,
  for (final other in all)
    if (other.parentId == category.id) other,
];

/// 這一組用了幾筆，包含子分類。伺服器沒有給時是 null，不能當成 0。
num? _sum(Iterable<num?> counts) => counts.any((count) => count == null)
    ? null
    : counts.fold<num>(0, (sum, count) => sum + count!);

num? usedThisYear(List<Category> all, Category category) =>
    _sum(withChildren(all, category).map((c) => c.usedThisYear));

num? usedEver(List<Category> all, Category category) =>
    _sum(withChildren(all, category).map((c) => c.usedCount));

/// 刪除時可以改到哪些分類：同一種收支，不能是正要刪的。
List<Category> moveTargets(List<Category> all, Category category) {
  final going = {for (final c in withChildren(all, category)) c.id};
  return [
    for (final (:parent, :children) in groupCategories(all, category.type))
      for (final option in [parent, ...children])
        if (!going.contains(option.id)) option,
  ];
}

List<T> moved<T>(List<T> list, int from, int to) {
  final next = [...list];
  next.insert(to, next.removeAt(from));
  return next;
}
