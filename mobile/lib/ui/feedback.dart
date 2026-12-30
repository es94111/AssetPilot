import 'dart:async';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../l10n.dart';
import 'controls.dart';
import 'icons.dart';
import 'palette.dart';

enum ApToastKind {
  success,
  error,

  /// 沒有圖示，用在「這裡不能操作」之類的說明。
  plain,
}

/// 底部的提示。成功 5 秒；有 [onAction]（例如復原）8 秒；錯誤留到使用者關閉。
///
/// [actionLabel] 沒給時是「復原」。
void apToast(
  BuildContext context,
  String message, {
  ApToastKind kind = ApToastKind.success,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  // 兩種主題都用深底，所以固定拿深色那組顏色。
  const p = ApPalette.dark;
  final messenger = ScaffoldMessenger.of(context);
  final error = kind == ApToastKind.error;
  final motion = MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: ApTime.dialog,
          reverseDuration: ApTime.exit,
        );
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        persist: error,
        showCloseIcon: error,
        duration: Duration(seconds: onAction == null ? 5 : 8),
        padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
        behavior: SnackBarBehavior.floating, // 有 margin 就一定要是浮動的
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        content: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: ApLayout.touch),
          child: Row(
            children: [
              if (kind != ApToastKind.plain) ...[
                Icon(
                  error ? ApIcons.triangleAlert : ApIcons.check,
                  size: 20,
                  color: error ? p.danger : p.text,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    message,
                    style: ApType.body.copyWith(color: p.text),
                  ),
                ),
              ),
              if (onAction != null)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: p.accentText),
                  onPressed: () {
                    messenger.hideCurrentSnackBar();
                    onAction();
                  },
                  child: Text(actionLabel ?? trKey('uiAppUndo')),
                ),
            ],
          ),
        ),
      ),
      snackBarAnimationStyle: motion,
    );
}

/// 沒有資料：角色圖、一句說明、下一步。
class ApEmptyState extends StatelessWidget {
  const ApEmptyState({
    super.key,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.action,
  });

  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// 不只一顆按鈕時自己排，取代 [actionLabel]。
  final Widget? action;

  @override
  Widget build(BuildContext context) => _Message(
    picture: SvgPicture.asset(
      'assets/brand/empty.svg',
      width: 120,
      height: 120,
      excludeFromSemantics: true,
    ),
    title: title,
    message: message,
    action:
        action ??
        (actionLabel == null
            ? null
            : ApButton(label: actionLabel!, onPressed: onAction)),
  );
}

/// 讀取失敗。先說資料有沒有事，再給「再試一次」。不放角色。
class ApErrorState extends StatelessWidget {
  const ApErrorState({
    super.key,
    this.title,
    this.message,
    required this.onRetry,
  });

  final String? title;
  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: _Message(
      picture: Icon(ApIcons.cloudOff, size: 40, color: context.ap.text3),
      title: title ?? trKey('uiAppErrorTitle'),
      message: message ?? trKey('uiAppErrorBody'),
      action: ApButton.outline(label: trKey('uiAppRetry'), onPressed: onRetry),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.picture,
    required this.title,
    this.message,
    this.action,
  });

  final Widget picture;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            picture,
            const SizedBox(height: 16),
            Text(title, style: ApType.section, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 4),
              Text(
                message!,
                style: ApType.body.copyWith(color: context.ap.text2),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    ),
  );
}

/// 骨架。前 300 毫秒什麼都不顯示，讀得快就不會閃一下。
class ApSkeleton extends StatefulWidget {
  const ApSkeleton({super.key, required this.child});

  /// 幾列清單的骨架，放在 `ApCard` 裡用。
  ApSkeleton.rows({super.key, int count = 4}) : child = _SkeletonRows(count);

  final Widget child;

  @override
  State<ApSkeleton> createState() => _ApSkeletonState();
}

class _ApSkeletonState extends State<ApSkeleton> {
  bool _visible = false;
  late final Timer _timer = Timer(const Duration(milliseconds: 300), () {
    if (mounted) setState(() => _visible = true);
  });

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: trKey('uiAppLoading'),
    child: ExcludeSemantics(
      child: Visibility.maintain(visible: _visible, child: widget.child),
    ),
  );
}

/// 骨架裡的一塊灰底。
class ApBone extends StatelessWidget {
  const ApBone({super.key, this.width, this.height = 14, this.radius = 6});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: context.ap.surface2,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

class _SkeletonRows extends StatelessWidget {
  const _SkeletonRows(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < count; i++)
        SizedBox(
          height: ApLayout.rowPhone,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const ApBone(width: 40, height: 40, radius: ApCorner.control),
                const SizedBox(width: 12),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ApBone(width: i.isEven ? 96 : 72, height: 16),
                    const SizedBox(height: 8),
                    const ApBone(width: 120, height: 12),
                  ],
                ),
                const Spacer(),
                const ApBone(width: 56, height: 16),
              ],
            ),
          ),
        ),
    ],
  );
}
