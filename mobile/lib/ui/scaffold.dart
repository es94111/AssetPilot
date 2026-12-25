import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import 'controls.dart';
import 'icons.dart';
import 'palette.dart';
import 'platform.dart';

/// iPhone 的底部導覽浮在頁面上，這裡告訴頁面被蓋住多高。
///
/// 外框預設把這段高度留白，所以沒改版的頁面不會被蓋住。[ApScaffold] 會把內容
/// 延伸到導覽下面，並把這段高度加進 `MediaQuery.padding.bottom`。
class ApShellInset extends InheritedWidget {
  const ApShellInset({super.key, required this.bottom, required super.child});

  final double bottom;

  /// 沒有浮動導覽時是 null。鍵盤打開時是 0，不是 null：頁面的結構只能看有沒有這一層，
  /// 跟著高度變的話，鍵盤一打開整頁就會重建，正在打字的欄位會失去焦點和內容。
  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ApShellInset>()?.bottom;

  @override
  bool updateShouldNotify(ApShellInset old) => old.bottom != bottom;
}

/// 底部導覽打開的頁面，標題外面再包一層，例如帳本名稱。只包 [ApScaffold.title]，
/// 給 `titleWidget` 的頁面自己處理。
class ApRootTitle extends InheritedWidget {
  const ApRootTitle({super.key, required this.wrap, required super.child});

  final Widget Function(Widget title) wrap;

  @override
  bool updateShouldNotify(ApRootTitle old) => false;
}

/// 每一頁的骨架：頂欄、頂端一條往下淡出的底色、內容。
///
/// [body] 是能捲動的清單時，底部留白用 `ApScaffold.bottomPadding(context)`，
/// 而且不要自己給 controller，iPhone 點狀態列才會回到頂端。
class ApScaffold extends StatelessWidget {
  const ApScaffold({
    super.key,
    this.title,
    this.titleWidget,
    this.actions = const [],
    required this.body,
    this.bottom,
    this.background,
    this.tint = true,
    this.barColor,
  });

  final String? title;

  /// 取代標題的元件，例如首頁的帳本切換。
  final Widget? titleWidget;

  /// 頂欄右邊的 `ApIconButton`，最多三個。
  final List<Widget> actions;
  final Widget body;

  /// 固定在底部的按鈕，例如「存好」。
  final Widget? bottom;

  /// 鋪在最下層的背景，例如首頁的天空。給了就不畫 [tint]。
  final Widget? background;
  final bool tint;

  /// 頂欄文字與圖示的顏色，放在天空上時給 `ApSky.text`。
  final Color? barColor;

  /// 清單最後面要留的高度，內容才不會停在導覽列下面。要在 [body] 裡面呼叫。
  static double bottomPadding(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + 16;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final inset = ApShellInset.maybeOf(context);
    final media = MediaQuery.of(context);
    final page = Scaffold(
      backgroundColor: p.bg,
      bottomNavigationBar: bottom == null
          ? null
          : SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: bottom,
              ),
            ),
      body: Stack(
        children: [
          if (background != null)
            Positioned.fill(child: background!)
          else if (tint)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 170,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [p.pageTint, p.bg],
                  ),
                ),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ApTopBar(
                title: title,
                titleWidget: titleWidget,
                actions: actions,
                color: barColor,
              ),
              Expanded(
                // 要讀 Scaffold 裡面的安全區，底部才會包含導覽的高度。
                child: Builder(
                  builder: (context) => MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: body,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (inset == null) return page;
    return LayoutBuilder(
      builder: (context, box) => OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: box.maxHeight + inset,
        maxHeight: box.maxHeight + inset,
        child: MediaQuery(
          data: media.copyWith(
            padding: media.padding.copyWith(bottom: inset),
            viewPadding: media.viewPadding.copyWith(bottom: inset),
          ),
          child: page,
        ),
      ),
    );
  }
}

/// 頂欄。可以返回時左邊自動出現返回鍵。
class ApTopBar extends StatelessWidget {
  const ApTopBar({
    super.key,
    this.title,
    this.titleWidget,
    this.actions = const [],
    this.color,
  });

  final String? title;
  final Widget? titleWidget;
  final List<Widget> actions;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? context.ap.text;
    final apple = apIsApple(context);
    final route = ModalRoute.of(context);
    final canPop = route?.impliesAppBarDismissal ?? false;
    final closes = route is PageRoute && route.fullscreenDialog;
    Widget? heading = titleWidget;
    if (heading == null && title != null) {
      heading = Semantics(
        header: true,
        namesRoute: true,
        child: Text(
          title!,
          style: (canPop ? ApType.section : ApType.title).copyWith(color: ink),
        ),
      );
      final root = canPop
          ? null
          : context.dependOnInheritedWidgetOfExactType<ApRootTitle>();
      if (root != null) heading = root.wrap(heading);
    }
    return SafeArea(
      bottom: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: apple ? 48 : 56),
        child: Padding(
          padding: EdgeInsets.zero,
          child: Row(
            children: [
              if (canPop)
                ApIconButton(
                  icon: closes
                      ? ApIcons.x
                      : apple
                      ? ApIcons.chevronLeft
                      : ApIcons.arrowLeft,
                  label: closes
                      ? MaterialLocalizations.of(context).closeButtonTooltip
                      : MaterialLocalizations.of(context).backButtonTooltip,
                  color: ink,
                  onPressed: () => Navigator.maybePop(context),
                )
              else
                const SizedBox(width: 16),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: heading,
                ),
              ),
              IconTheme.merge(
                data: IconThemeData(color: ink),
                child: Row(mainAxisSize: MainAxisSize.min, children: actions),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
