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
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  // 把手畫在標題列裡，才能和標題一起排。
  showDragHandle: false,
  sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: ApTime.sheet,
          reverseDuration: ApTime.exit,
          curve: ApTime.ease,
        ),
  builder: (context) => ApSheet(
    title: title,
    doneLabel: doneLabel,
    onDone: onDone,
    scrollable: scrollable,
    child: Builder(builder: builder),
  ),
);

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
