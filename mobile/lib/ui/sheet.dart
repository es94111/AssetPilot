import 'package:flutter/gestures.dart' show VelocityTracker;
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../l10n.dart';
import 'controls.dart';
import 'icons.dart';
import 'palette.dart';
import 'platform.dart';

/// 從底部滑出的面板，可以往下拉關閉，平板最寬 640。會蓋住底部導覽。
///
/// [builder] 只給內容，太長會自己捲動。標題列依平台：iPhone 是「取消、標題、
/// 完成」；Android 是標題加 ✕，[doneLabel] 變成底部的大按鈕。
/// [onDone] 自己決定要不要關閉，回傳值用 `Navigator.pop(context, 值)`。
/// [scrollable] 給 false 時，內容自己負責捲動（例如放 `ListView`）。
Future<T?> apShowSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  String? doneLabel,
  VoidCallback? onDone,
  bool scrollable = true,
}) => apOpenSheet<T>(
  context,
  (context) => ApSheet(
    title: title,
    doneLabel: doneLabel,
    onDone: onDone,
    scrollable: scrollable,
    child: Builder(builder: builder),
  ),
);

/// 打開底部面板。App 裡的面板都從這裡開，動作才會一樣；內容用 [ApSheet] 排。
///
/// [drag] 是能不能往下拉關閉，[dismissible] 是按外面的暗處能不能關。面板裡放
/// `PopScope(canPop: false)` 時，往下拉也會被擋下來並彈回原位。
Future<T?> apOpenSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool drag = true,
  bool dismissible = true,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final words = MaterialLocalizations.of(context);
  final still = MediaQuery.disableAnimationsOf(context);
  return navigator.push(
    _SheetRoute<T>(
      builder: builder,
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      isScrollControlled: true,
      useSafeArea: true,
      // 把手畫在標題列裡，才能和標題一起排。
      showDragHandle: false,
      enableDrag: drag,
      isDismissible: dismissible,
      barrierLabel: words.scrimLabel,
      barrierOnTapHint: words.scrimOnTapHint(words.bottomSheetLabel),
      modalBarrierColor: Theme.of(context).colorScheme.scrim
          .withValues(alpha: .32),
      sheetAnimationStyle: still
          ? AnimationStyle.noAnimation
          : AnimationStyle(
              duration: ApTime.sheet,
              reverseDuration: ApTime.exit,
              curve: ApTime.ease,
              // 不反過來的話，按下關閉後前半段幾乎不動。網頁也是同一條。
              reverseCurve: ApTime.ease.flipped,
            ),
    ),
  );
}

/// 手指放開時，面板用當時的速度繼續往下，不會突然加速或停一下。
class _SheetRoute<T> extends ModalBottomSheetRoute<T> {
  _SheetRoute({
    required super.builder,
    required super.capturedThemes,
    required super.isScrollControlled,
    required super.useSafeArea,
    required super.showDragHandle,
    required super.enableDrag,
    required super.isDismissible,
    required super.barrierLabel,
    required super.barrierOnTapHint,
    required super.modalBarrierColor,
    required super.sheetAnimationStyle,
  });

  VelocityTracker? _finger;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Listener(
    onPointerDown: (event) =>
        _finger = VelocityTracker.withKind(event.kind)
          ..addPosition(event.timeStamp, event.position),
    onPointerMove: (event) =>
        _finger?.addPosition(event.timeStamp, event.position),
    child: super.buildPage(context, animation, secondaryAnimation),
  );

  /// 面板自己的高度。動畫的 0 到 1 就是這段距離。
  double get _height {
    var height = 0.0;
    void visit(Element element) {
      if (height > 0) return;
      if (element.widget is BottomSheet) {
        height = (element.renderObject! as RenderBox).size.height;
      } else {
        element.visitChildren(visit);
      }
    }

    subtreeContext?.visitChildElements(visit);
    return height;
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    final at = controller!.value;
    // 拉到一半放開才會停在中間。按 ✕ 或外面的時候，照平常的時間關。
    if (forward || controller!.isAnimating || at <= 0 || at >= 1) {
      return super.createSimulation(forward: forward);
    }
    final height = _height;
    final speed = _finger?.getVelocity().pixelsPerSecond.dy ?? 0;
    return SpringSimulation(
      Springs.standardDefaultSpatial,
      at,
      0,
      speed <= 0 || height <= 0 ? 0 : -speed / height,
      // 已經看不到了就結束，不等最後不到一像素的移動。
      tolerance: const Tolerance(distance: .005, velocity: .05),
      snapToEnd: true,
    );
  }
}

/// [apShowSheet] 的外觀。要自己控制按鈕能不能按時，在 builder 外直接用這個。
class ApSheet extends StatelessWidget {
  const ApSheet({
    super.key,
    required this.title,
    required this.child,
    this.doneLabel,
    this.onDone,
    this.scrollable = true,
  });

  final String title;
  final Widget child;
  final String? doneLabel;
  final VoidCallback? onDone;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final apple = apIsApple(context);
    final close = Navigator.of(context).pop;
    final heading = Semantics(
      header: true,
      namesRoute: true,
      child: Text(
        title,
        style: ApType.section,
        textAlign: apple ? TextAlign.center : TextAlign.start,
      ),
    );
    final media = MediaQuery.of(context);
    return Padding(
      // 鍵盤出現時整個面板往上移。
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 8),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: p.lineStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
            child: apple
                ? Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: ApButton.text(
                            label: trKey(
                              doneLabel == null
                                  ? 'commonClose'
                                  : 'commonCancel',
                            ),
                            onPressed: close,
                          ),
                        ),
                      ),
                      Expanded(flex: 2, child: heading),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: doneLabel == null
                              ? null
                              : ApButton.text(
                                  label: doneLabel!,
                                  onPressed: onDone,
                                ),
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      const SizedBox(width: 12),
                      Expanded(child: heading),
                      ApIconButton(
                        icon: ApIcons.x,
                        label: trKey('commonClose'),
                        onPressed: close,
                      ),
                    ],
                  ),
          ),
          Flexible(
            child: scrollable ? SingleChildScrollView(child: child) : child,
          ),
          if (!apple && doneLabel != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: ApButton(
                label: doneLabel!,
                onPressed: onDone,
                large: true,
              ),
            ),
          SizedBox(
            height: media.viewInsets.bottom > 0
                ? 12
                : media.viewPadding.bottom.clamp(16.0, 48.0),
          ),
        ],
      ),
    );
  }
}
