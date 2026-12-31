import 'dart:ui' show ImageFilter;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../l10n.dart';
import 'icons.dart';
import 'motion.dart';
import 'palette.dart';
import 'platform.dart';

/// 導覽的一個目的地。
@immutable
class ApDestination {
  const ApDestination({
    required this.id,
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// 記一筆的類型，長按＋時可以直接選。值和伺服器的 `type` 相同。
enum ApAddType { expense, income, transfer }

/// 手機底部五格：四個目的地，中間是＋。
///
/// iPhone 是浮起的膠囊；Android 貼底、不透明。官方的 Liquid Glass 元件推出後
/// 只需要換這個檔案。
class ApNavBar extends StatelessWidget {
  const ApNavBar({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.onAdd,
  }) : assert(destinations.length == 4);

  final List<ApDestination> destinations;
  final String selected;
  final ValueChanged<String> onSelected;

  /// 短按是 null（用預設的支出），長按選了類型就是那一種。
  final ValueChanged<ApAddType?> onAdd;

  static const capsuleHeight = 64.0;

  @override
  Widget build(BuildContext context) {
    // 導覽列的字和系統一樣只放大一點，五格才排得下。
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Builder(
        builder: (context) {
          final apple = apIsApple(context);
          final items = [
            for (final (index, item) in destinations.indexed) ...[
              if (index == 2)
                Expanded(
                  child: Center(child: ApAddButton(onAdd: onAdd)),
                ),
              Expanded(
                child: _NavItem(
                  item: item,
                  selected: item.id == selected,
                  pill: !apple,
                  onTap: () => onSelected(item.id),
                ),
              ),
            ],
          ];
          return Semantics(
            container: true,
            explicitChildNodes: true,
            label: trKey('uiAppNavigation'),
            child: apple ? _Capsule(items: items) : _Docked(items: items),
          );
        },
      ),
    );
  }
}

class _Docked extends StatelessWidget {
  const _Docked({required this.items});

  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 80,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(children: items),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.items});

  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final media = MediaQuery.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 有手勢條的 iPhone 離底 24，有主畫面鍵的離底 12。
    final gap = media.viewPadding.bottom > 0 ? 24.0 : 12.0;
    const shape = BorderRadius.all(Radius.circular(ApNavBar.capsuleHeight / 2));
    return SizedBox(
      height: ApNavBar.capsuleHeight + gap + 8,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 內容捲到導覽下面時往底部淡出。
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: ApNavBar.capsuleHeight + gap + 20,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [p.bg.withValues(alpha: 0), p.bg],
                    stops: const [0, .78],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: gap,
            height: ApNavBar.capsuleHeight,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: shape,
                    boxShadow: dark ? ApShadow.floatDark : ApShadow.float,
                  ),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: ApTransparency.reduced,
                    builder: (context, reduced, _) {
                      final opaque = reduced || media.highContrast;
                      final face = DecoratedBox(
                        decoration: BoxDecoration(
                          color: opaque
                              ? p.raised
                              : p.raised.withValues(alpha: .85),
                          borderRadius: shape,
                          border: dark || media.highContrast
                              ? Border.all(
                                  color: media.highContrast
                                      ? p.lineStrong
                                      : p.line,
                                )
                              : null,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(children: items),
                        ),
                      );
                      return ClipRRect(
                        borderRadius: shape,
                        child: opaque
                            ? face
                            // 整個畫面只有這一層模糊。
                            : BackdropFilter(
                                filter: ImageFilter.blur(
                                  sigmaX: 10,
                                  sigmaY: 10,
                                ),
                                child: face,
                              ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.item,
    required this.selected,
    required this.pill,
    required this.onTap,
  });

  final ApDestination item;
  final bool selected;

  /// Android 與側欄選取時，圖示後面有一塊淡底。
  final bool pill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final color = selected ? p.accentText : p.text2;
    final icon = Icon(
      selected ? item.selectedIcon : item.icon,
      size: 24,
      color: color,
    );
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkResponse(
          onTap: onTap,
          radius: 36,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56, minWidth: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                pill
                    ? AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : ApTime.toggle,
                        width: 60,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected
                              ? p.accentSoft
                              : p.accentSoft.withValues(alpha: 0),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: icon,
                      )
                    : icon,
                SizedBox(height: pill ? 4 : 3),
                Text(
                  item.label,
                  maxLines: 1,
                  softWrap: false,
                  style: ApType.tiny.copyWith(
                    color: color,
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

/// ＋。短按記一筆，長按選支出、收入、轉帳；報讀軟體用「動作」選單選。
class ApAddButton extends StatefulWidget {
  const ApAddButton({
    super.key,
    required this.onAdd,
    this.menuOffset = const Offset(-50, 12),
  });

  final ValueChanged<ApAddType?> onAdd;

  /// 長按選單的位置，預設和＋置中對齊。
  final Offset menuOffset;

  @override
  State<ApAddButton> createState() => _ApAddButtonState();
}

class _ApAddButtonState extends State<ApAddButton> {
  final _menu = MenuController();

  static String _label(ApAddType type) => trKey(switch (type) {
    ApAddType.expense => 'featuresCommonExpense',
    ApAddType.income => 'featuresCommonIncome',
    ApAddType.transfer => 'featuresTransactionsTransfer',
  });

  static IconData _icon(ApAddType type) => switch (type) {
    ApAddType.expense => ApIcons.arrowUpRight,
    ApAddType.income => ApIcons.arrowDownLeft,
    ApAddType.transfer => ApIcons.arrowLeftRight,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return MenuAnchor(
      controller: _menu,
      alignmentOffset: widget.menuOffset,
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(p.raised),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(8),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: 6),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ApCorner.card),
            side: dark ? BorderSide(color: p.line) : BorderSide.none,
          ),
        ),
      ),
      menuChildren: [
        for (final type in ApAddType.values)
          MenuItemButton(
            style: const ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size(156, 52)),
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 18),
              ),
            ),
            leadingIcon: Icon(_icon(type), size: 22, color: p.text2),
            onPressed: () => widget.onAdd(type),
            child: Text(
              _label(type),
              style: ApType.row.copyWith(color: p.text),
            ),
          ),
      ],
      child: Semantics(
        container: true,
        button: true,
        label: trKey('mobileLegacyAddTransaction'),
        hint: trKey('uiAppAddHint'),
        excludeSemantics: true,
        onTap: () => widget.onAdd(null),
        customSemanticsActions: {
          for (final type in ApAddType.values)
            CustomSemanticsAction(label: _label(type)): () =>
                widget.onAdd(type),
        },
        child: ApPress(
          scale: .95,
          child: Material(
            color: p.accent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              focusColor: p.onAccent.withValues(alpha: .25),
              onTap: () => widget.onAdd(null),
              onLongPress: _menu.open,
              // 鍵盤與滑鼠沒有長按，用右鍵。
              onSecondaryTap: _menu.open,
              child: SizedBox.square(
                dimension: 56,
                child: Icon(ApIcons.plus, size: 28, color: p.onAccent),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 平板的窄側欄，80 寬，圖示加文字。最上面是＋，最下面是最後一個目的地（更多）。
class ApNavRail extends StatelessWidget {
  const ApNavRail({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.onAdd,
  });

  final List<ApDestination> destinations;
  final String selected;
  final ValueChanged<String> onSelected;
  final ValueChanged<ApAddType?> onAdd;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    Widget item(ApDestination destination) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: _NavItem(
        item: destination,
        selected: destination.id == selected,
        pill: true,
        onTap: () => onSelected(destination.id),
      ),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: trKey('uiAppNavigation'),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.surface,
            border: BorderDirectional(end: BorderSide(color: p.line)),
          ),
          child: SafeArea(
            right: false,
            child: SizedBox(
              width: ApLayout.rail,
              child: CustomScrollView(
                primary: false,
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Column(
                      children: [
                        const SizedBox(height: 16),
                        ApAddButton(
                          onAdd: onAdd,
                          menuOffset: const Offset(0, 8),
                        ),
                        const SizedBox(height: 16),
                        ...destinations.take(destinations.length - 1).map(item),
                        const Spacer(),
                        item(destinations.last),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
