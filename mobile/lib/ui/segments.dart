import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import 'motion.dart';
import 'palette.dart';
import 'platform.dart';

/// 2～4 選 1，例如支出、收入、轉帳。切換時輕輕震一下。
class ApSegmented<T> extends StatelessWidget {
  const ApSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  }) : assert(options.length >= 2 && options.length <= 4);

  final List<(T, String)> options;
  final T value;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final index = options.indexWhere((option) => option.$1 == value);
    final still = MediaQuery.disableAnimationsOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        Positioned.fill(
          top: 4,
          bottom: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.surface2,
              borderRadius: BorderRadius.circular(ApCorner.control),
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: index < 0
                  ? null
                  : AnimatedAlign(
                      duration: still ? Duration.zero : ApTime.toggle,
                      curve: ApTime.ease,
                      alignment: AlignmentDirectional(
                        index * 2 / (options.length - 1) - 1,
                        0,
                      ),
                      child: FractionallySizedBox(
                        widthFactor: 1 / options.length,
                        heightFactor: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: p.raised,
                            borderRadius: BorderRadius.circular(9),
                            border: dark
                                ? Border.all(color: p.lineStrong)
                                : null,
                            boxShadow: dark ? null : ApShadow.card,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
        Material(
          type: MaterialType.transparency,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (option, label) in options)
                  Expanded(
                    child: Semantics(
                      button: true,
                      inMutuallyExclusiveGroup: true,
                      selected: option == value,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(ApCorner.control),
                        onTap: onChanged == null
                            ? null
                            : () {
                                if (option == value) return;
                                apHaptic(ApHaptic.switched);
                                onChanged!(option);
                              },
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: ApLayout.touch,
                          ),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 8,
                          ),
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            style: ApType.body.copyWith(
                              color: option == value ? p.text : p.text2,
                              fontWeight: option == value
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 頁內分頁，例如持股、交易、股利。放不下時可以左右滑。
class ApTabs extends StatefulWidget {
  const ApTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final EdgeInsets padding;

  @override
  State<ApTabs> createState() => _ApTabsState();
}

class _ApTabsState extends State<ApTabs> {
  final _scroll = ScrollController();
  final _selected = GlobalKey();

  @override
  void didUpdateWidget(ApTabs old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _reveal();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 轉向或字級改變後，選中的分頁可能又跑到外面。
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    _reveal();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 字很大或分頁很多時，選中的那一個要完整看得到。只捲這一排，不動外面的頁面。
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final target = _selected.currentContext?.findRenderObject();
    if (!mounted || target == null || !_scroll.hasClients) return;
    final position = _scroll.position;
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      position.ensureVisible(target, alignmentPolicy: policy);
    }
  });

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final ApTabs(:labels, :index, :onChanged, :padding) = widget;
    return Stack(
      children: [
        Positioned(
          left: padding.left,
          right: padding.right,
          bottom: 0,
          child: Divider(height: 1, color: p.line),
        ),
        SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          // 每個分頁左右各多 11 的觸控範圍，扣掉才會和頁面切齊。
          padding: padding.copyWith(
            left: math.max(0, padding.left - 11),
            right: math.max(0, padding.right - 11),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              children: [
                for (final (i, label) in labels.indexed)
                  Semantics(
                    key: i == index ? _selected : null,
                    button: true,
                    selected: i == index,
                    child: InkWell(
                      onTap: i == index ? null : () => onChanged(i),
                      borderRadius: BorderRadius.circular(ApCorner.tag),
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: ApLayout.touch,
                          minWidth: ApLayout.touch,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                        child: IntrinsicWidth(
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              // 用粗體的寬度佔位，切換時旁邊的字才不會移動。
                              ExcludeSemantics(
                                child: Visibility.maintain(
                                  visible: false,
                                  child: Text(label, style: _style(p, true)),
                                ),
                              ),
                              Text(label, style: _style(p, i == index)),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                height: 3,
                                child: _TabLine(i == index),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  TextStyle _style(ApPalette p, bool selected) => ApType.body.copyWith(
    color: selected ? p.text : p.text2,
    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
  );
}

/// 選中分頁下面的線，從中間長出來。時間和網頁的 `.ui-tab-link::after` 相同。
class _TabLine extends StatelessWidget {
  const _TabLine(this.on);

  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: on ? 1 : 0,
    duration: apTime(context, ApTime.press),
    child: AnimatedFractionallySizedBox(
      widthFactor: on ? 1 : .65,
      duration: apTime(context, ApTime.toggle),
      curve: ApTime.ease,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.ap.accent,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
      ),
    ),
  );
}
