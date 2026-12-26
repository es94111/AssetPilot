import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'add_form.dart';

/// 兩排常用的子分類。第一排跟著時間，第二排固定。
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({
    super.key,
    required this.form,
    required this.onAll,
    required this.oneRow,
    required this.missed,
  });

  final AddForm form;
  final VoidCallback onAll;

  /// 矮螢幕只放一排，左右滑看其他的。
  final bool oneRow;

  /// 沒選分類就按了存好幾次，每次晃一下。
  final int missed;

  /// 建議的在最前面，總數不變，不會多出一排。
  /// 從「全部分類」選的不在十個裡時，放在第一排最後一格，其他位置不動。
  List<String> _ids(bool single) {
    final order = form.arrangement;
    final first = form.suggested;
    final usual = single ? order.likely : [...order.now, ...order.fixed];
    final ids = {
      ...first,
      ...usual,
    }.take(math.max(first.length, usual.length)).toList();
    final picked = form.categoryId;
    if (picked == null || form.category == null || ids.contains(picked)) {
      return ids;
    }
    if (ids.isEmpty) return [picked];
    // 只有一排時放最前面，不用滑就看得到。
    if (single) return [picked, ...ids];
    final last = math.max(first.length, math.max(0, order.now.length - 1));
    if (last < ids.length) {
      ids[last] = picked;
    } else {
      ids.add(picked);
    }
    return ids;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final columns = scale >= 1.6
        ? 3
        : scale >= 1.3
        ? 4
        : 5;
    final wrong = form.problem == AddProblem.category;
    final single = oneRow && columns == 5;
    final ids = _ids(single);
    final names = <String, int>{};
    for (final category in form.selectable) {
      names[category.name] = (names[category.name] ?? 0) + 1;
    }
    final tiles = [
      for (final id in ids)
        if (form.categoryById(id) case final Category category)
          CategoryTile(
            key: ValueKey('add-category-$id'),
            category: category,
            parent: form.categoryById(category.parentId)?.name ?? '',
            // 兩個父分類都有「其他」時，要分得出是哪一個。
            showParent: names[category.name]! > 1,
            selected: id == form.categoryId,
            onTap: () => form.pickCategory(id),
          ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: wrong,
                child: Row(
                  children: [
                    if (wrong) ...[
                      Icon(ApIcons.circleAlert, size: 18, color: p.danger),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        trKey(
                          wrong
                              ? 'uiAddNeedCategory'
                              : form.suggested.isNotEmpty
                              ? 'uiAddSuggested'
                              : form.arrangement.personal
                              ? 'uiAddNowCommon'
                              : 'uiAddCommon',
                        ),
                        style: ApType.body.copyWith(
                          color: wrong ? p.danger : p.text2,
                          fontWeight: wrong ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ApLink(label: trKey('uiAddAllCategories'), onTap: onAll),
          ],
        ),
        if (tiles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              trKey('uiAddNoCategories'),
              textAlign: TextAlign.center,
              style: ApType.body.copyWith(color: p.text2),
            ),
          )
        else
          _Shake(
            times: missed,
            child: single
                ? SingleChildScrollView(
                    // 滑到後面時來了新的建議，回到最前面才看得到。
                    key: ValueKey(form.suggested.join('、')),
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final tile in tiles)
                          SizedBox(width: 70, child: tile),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < tiles.length; i += columns)
                        Padding(
                          padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                          child: IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var c = i; c < i + columns; c++)
                                  Expanded(
                                    child: c < tiles.length
                                        ? tiles[c]
                                        : const SizedBox(),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }
}

/// 一格分類：圖示加名稱，至少 72 高。
class CategoryTile extends StatelessWidget {
  const CategoryTile({
    super.key,
    required this.category,
    required this.parent,
    required this.selected,
    required this.onTap,
    this.showParent = false,
  });

  final Category category;
  final String parent;
  final bool showParent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final ink = selected ? p.accentText : p.text2;
    final radius = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: parent.isEmpty ? category.name : '${category.name}，$parent',
      excludeSemantics: true,
      // 裡面的按鈕不朗讀，所以動作要寫在這一層，報讀軟體才按得動。
      onTap: onTap,
      child: Material(
        color: selected ? p.accentSoft : p.accentSoft.withValues(alpha: 0),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: selected
              ? BorderSide(color: p.accent, width: 2)
              : BorderSide.none,
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  categoryStyle(
                    name: category.name,
                    parent: parent,
                    color: category.color,
                    kind: category.type,
                  ).icon,
                  size: 24,
                  color: ink,
                ),
                const SizedBox(height: 5),
                Text(
                  showParent && parent.isNotEmpty
                      ? '$parent\n${category.name}'
                      : category.name,
                  textAlign: TextAlign.center,
                  style: ApType.sub.copyWith(
                    color: ink,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 左右輕晃一次。減少動態時不動，只看標題的紅字。
class _Shake extends StatelessWidget {
  const _Shake({required this.times, required this.child});

  final int times;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey(times),
    tween: Tween(begin: 0, end: 1),
    duration: times == 0 || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : ApTime.chart,
    builder: (context, t, child) => Transform.translate(
      offset: Offset(math.sin(t * math.pi * 4) * 6 * (1 - t), 0),
      child: child,
    ),
    child: child,
  );
}
