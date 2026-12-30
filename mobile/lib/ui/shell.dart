import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../home_preferences.dart';
import 'nav_bar.dart';
import 'nav_editor.dart';
import 'palette.dart';
import 'platform.dart';
import 'scaffold.dart';

/// 每個分頁都有自己的返回紀錄。平板側欄依這個順序列出。
const List<String> apSectionIds = ['home', ...mobileNavigationIds, 'more'];

/// 導覽外框：手機底部五格，平板左邊窄側欄，以及各分頁自己的 Navigator。
///
/// 只負責版面與切換；要開哪一頁、＋按下去做什麼由外面決定。
class ApShell extends StatefulWidget {
  const ApShell({
    super.key,
    required this.selected,
    required this.pinned,
    required this.navigators,
    required this.pageBuilder,
    required this.onSelected,
    required this.onAdd,
    this.epoch = 0,
  });

  /// 換了帳本就加一，每一頁都是新的內容，整塊重新淡入。
  final int epoch;

  /// 目前的分頁，[apSectionIds] 其中一個。
  final String selected;

  /// 手機底部自選的兩格。
  final List<String> pinned;
  final Map<String, GlobalKey<NavigatorState>> navigators;
  final Widget Function(String id) pageBuilder;
  final ValueChanged<String> onSelected;
  final ValueChanged<ApAddType?> onAdd;

  /// 這個寬度是不是用底部導覽。手機橫放也算。
  static bool isCompact(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.shortestSide < ApLayout.tablet;
  }

  /// 導覽上看得到的分頁。
  static List<String> visibleIds(BuildContext context, List<String> pinned) =>
      isCompact(context) ? ['home', ...pinned, 'more'] : apSectionIds;

  @override
  State<ApShell> createState() => _ApShellState();
}

class _ApShellState extends State<ApShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// 已經建立過的分頁。沒打開過的不建立，免得一啟動就把每一頁的資料都抓一次。
  final Set<String> _built = {};

  late final AnimationController _sectionTransition = AnimationController(
    vsync: this,
    duration: ApTime.expand,
    value: 1,
  );
  late final Animation<double> _sectionOpacity = _sectionTransition
      .drive(CurveTween(curve: ApTime.ease))
      .drive(Tween(begin: 0.64, end: 1.0));

  @override
  void didUpdateWidget(covariant ApShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 換帳本和換分頁一樣：不同的內容，沒有前後關係，輕輕帶一下就好。
    if ((widget.selected != oldWidget.selected ||
            widget.epoch != oldWidget.epoch) &&
        !MediaQuery.disableAnimationsOf(context)) {
      _sectionTransition.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sectionTransition.value = 1;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sectionTransition.dispose();
    super.dispose();
  }

  /// 有側欄時，畫面左上角不是頁面，頁面收不到「點狀態列」，由外框代為捲回頂端。
  @override
  void handleStatusBarTap() {
    super.handleStatusBarTap();
    if (!mounted || ApShell.isCompact(context)) return;
    if (ModalRoute.of(context)?.isCurrent ?? true) _scrollToTop();
  }

  void _scrollToTop() {
    ModalRoute<Object?>? top;
    widget.navigators[widget.selected]?.currentState?.popUntil((route) {
      if (route is ModalRoute<Object?>) top = route;
      return true;
    });
    final page = top?.subtreeContext;
    if (page == null) return;
    final controller = PrimaryScrollController.maybeOf(page);
    if (controller == null || !controller.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpTo(0);
    } else {
      controller.animateTo(
        0,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCirc,
      );
    }
  }

  /// 再點一次目前的分頁：先回到這個分頁的第一頁，已經在第一頁就捲回頂端。
  void _select(String id) {
    if (id != widget.selected) return widget.onSelected(id);
    final navigator = widget.navigators[id]?.currentState;
    if (navigator?.canPop() ?? false) {
      navigator!.popUntil((route) => route.isFirst);
    } else {
      _scrollToTop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = ApShell.isCompact(context);
    final visible = ApShell.visibleIds(context, widget.pinned);
    final lit = visible.contains(widget.selected) ? widget.selected : 'more';
    final destinations = [for (final id in visible) apDestination(id)];
    _built.addAll({'home', ...widget.pinned, widget.selected});

    // Keep only the selected section on screen. Each section retains its own
    // navigator, scroll position, and form state, including during fast switches.
    final sections = ColoredBox(
      color: context.ap.bg,
      child: FadeTransition(
        opacity: _sectionOpacity,
        child: IndexedStack(
          index: apSectionIds.indexOf(widget.selected),
          sizing: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            for (final id in apSectionIds)
              _built.contains(id) ? _section(id) : const SizedBox.shrink(),
          ],
        ),
      ),
    );

    if (!compact) {
      return Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ApNavRail(
              destinations: destinations,
              selected: lit,
              onSelected: _select,
              onAdd: widget.onAdd,
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                child: SafeArea(top: false, bottom: false, child: sections),
              ),
            ),
          ],
        ),
      );
    }
    final floating = apIsApple(context);
    return Scaffold(
      extendBody: floating,
      body: SafeArea(
        top: false,
        bottom: false,
        child: floating ? _UnderCapsule(child: sections) : sections,
      ),
      bottomNavigationBar: ApNavBar(
        destinations: destinations,
        selected: lit,
        onSelected: _select,
        onAdd: widget.onAdd,
      ),
    );
  }

  Widget _section(String id) {
    final active = id == widget.selected;
    return NavigatorPopHandler<Object?>(
      enabled: active,
      onPopWithResult: (_) {
        if (active) widget.navigators[id]?.currentState?.maybePop();
      },
      child: ExcludeFocus(
        excluding: !active,
        child: HeroControllerScope.none(
          child: Navigator(
            key: widget.navigators[id],
            clipBehavior: Clip.none,
            pages: [
              MaterialPage<void>(
                // 換分頁不是打開新畫面，報讀軟體的焦點留在按下的那一格。
                includeRouteSemantics: false,
                child: widget.pageBuilder(id),
              ),
            ],
            onDidRemovePage: (_) {},
          ),
        ),
      ),
    );
  }
}

/// 把膠囊佔掉的高度留白，並告訴 [ApScaffold] 有多高。
///
/// 高度直接讀外層 Scaffold 算好的底部安全區；鍵盤打開時 Scaffold 會讓它變成 0。
class _UnderCapsule extends StatelessWidget {
  const _UnderCapsule({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final strip = MediaQuery.paddingOf(context).bottom;
    return ApShellInset(
      bottom: strip,
      child: Padding(
        padding: EdgeInsets.only(bottom: strip),
        child: MediaQuery.removePadding(
          context: context,
          removeBottom: true,
          child: child,
        ),
      ),
    );
  }
}
