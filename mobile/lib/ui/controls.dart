import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../l10n.dart';
import 'icons.dart';
import 'motion.dart';
import 'palette.dart';

enum _ButtonKind { solid, soft, outline, text, danger, dangerSolid }

/// 按鈕。一個畫面最多一個實心按鈕，其他用外框或文字。
///
/// 看起來 44 高，可以按的範圍是 48。[onPressed] 是 null 就停用；
/// [busy] 時轉圈並擋住重複按。
class ApButton extends StatelessWidget {
  /// 實心，畫面上最主要的那一個動作。
  const ApButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.large = false,
  }) : _kind = _ButtonKind.solid;

  /// 淺底，卡片裡最主要的動作。畫面上已經有一顆實心的，或同時有好幾張卡片時用。
  const ApButton.soft({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.large = false,
  }) : _kind = _ButtonKind.soft;

  /// 外框，次要動作。
  const ApButton.outline({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.large = false,
  }) : _kind = _ButtonKind.outline;

  /// 只有文字，取消或卡片裡的小動作。
  const ApButton.text({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.large = false,
  }) : _kind = _ButtonKind.text;

  /// 外框紅字，進入刪除流程的入口。
  const ApButton.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.large = false,
  }) : _kind = _ButtonKind.danger;

  /// 實心紅底，只用在刪除的最後確認。
  const ApButton.dangerSolid({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.large = false,
  }) : _kind = _ButtonKind.dangerSolid;

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;

  /// 56 高，給頁面底部滿版的「存好」。
  final bool large;
  final _ButtonKind _kind;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final (background, ink, border) = switch (_kind) {
      _ButtonKind.solid => (p.accent, p.onAccent, null),
      _ButtonKind.soft => (p.accentSoft, p.accentText, null),
      _ButtonKind.outline => (Colors.transparent, p.text, p.lineStrong),
      _ButtonKind.text => (Colors.transparent, p.accentText, null),
      _ButtonKind.danger => (Colors.transparent, p.danger, p.lineStrong),
      _ButtonKind.dangerSolid => (p.dangerSolid, ApPalette.light.surface, null),
    };
    final style = ButtonStyle(
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.disabled) &&
                background != Colors.transparent
            ? p.surface2
            : background,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? p.text3 : ink,
      ),
      iconColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? p.text3 : ink,
      ),
      overlayColor: WidgetStatePropertyAll(ink.withValues(alpha: .1)),
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(
                // 實心按鈕的外框要和底色分得開。
                color: background == Colors.transparent ? p.focus : p.text,
                width: 2,
              )
            : border == null
            ? BorderSide.none
            : BorderSide(
                color: states.contains(WidgetState.disabled) ? p.line : border,
              ),
      ),
      minimumSize: WidgetStatePropertyAll(Size(44, large ? 56 : 44)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: _kind == _ButtonKind.text ? 12 : 18,
          vertical: 8,
        ),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(large ? 16 : ApCorner.control),
        ),
      ),
      textStyle: WidgetStatePropertyAll(
        Theme.of(context).textTheme.labelLarge?.copyWith(
          fontSize: large ? 17 : 15,
          fontWeight: large ? FontWeight.w700 : FontWeight.w600,
        ),
      ),
      tapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
    );
    final text = Text(label, textAlign: TextAlign.center);
    final leading = busy
        ? SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: p.text3),
          )
        : icon == null
        ? null
        : Icon(icon, size: 20);
    return ApPress(
      on: !busy && onPressed != null,
      child: TextButton(
        style: style,
        onPressed: busy ? null : onPressed,
        child: leading == null
            ? text
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  leading,
                  const SizedBox(width: 8),
                  Flexible(child: text),
                ],
              ),
      ),
    );
  }
}

/// 只有圖示的按鈕，48 見方。[label] 會朗讀，長按也會顯示。
class ApIconButton extends StatelessWidget {
  const ApIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  /// 右上角的數字，0 不顯示。朗讀時要自己把數量寫進 [label]。
  final int badge;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final glyph = Icon(icon, size: 22);
    return IconButton(
      tooltip: label,
      onPressed: onPressed,
      color: color ?? p.text,
      disabledColor: p.text3,
      icon: badge <= 0
          ? glyph
          : Badge(
              backgroundColor: p.accent,
              textColor: p.onAccent,
              textStyle: DefaultTextStyle.of(context).style
                  .merge(ApType.tiny)
                  .copyWith(height: 1.2),
              label: ExcludeSemantics(
                child: Text(badge > 99 ? '99+' : '$badge'),
              ),
              child: glyph,
            ),
    );
  }
}

/// 篩選標籤。看起來 40 高，可以按的範圍是 48。
///
/// 給 [onRemove] 時選取後右邊有 ✕；[dropdown] 表示按下會打開選單。
class ApChip extends StatelessWidget {
  const ApChip({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    this.dropdown = false,
    this.onTap,
    this.onRemove,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final bool dropdown;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final ink = selected ? p.accentText : p.text2;
    final removable = selected && onRemove != null;
    final body = Padding(
      // 名稱很長時會換行，上下要留白才不會碰到外框。
      padding: EdgeInsetsDirectional.fromSTEB(12, 10, removable ? 4 : 12, 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: ink),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              style: ApType.body.copyWith(
                fontSize: 14,
                height: 20 / 14,
                fontWeight: FontWeight.w500,
                color: ink,
              ),
            ),
          ),
          if (dropdown && !removable) ...[
            const SizedBox(width: 4),
            Icon(ApIcons.chevronDown, size: 16, color: ink),
          ],
        ],
      ),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: ApLayout.touch),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            top: 4,
            bottom: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: selected ? p.accentSoft : p.surface,
                borderRadius: BorderRadius.circular(ApCorner.control),
                border: selected ? null : Border.all(color: p.lineStrong),
              ),
            ),
          ),
          Material(
            type: MaterialType.transparency,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Semantics(
                    button: true,
                    selected: selected,
                    child: InkWell(
                      onTap: onTap,
                      borderRadius: BorderRadius.circular(ApCorner.control),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: ApLayout.touch,
                          minWidth: 44,
                        ),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: body,
                        ),
                      ),
                    ),
                  ),
                ),
                if (removable)
                  IconButton(
                    tooltip: trKey('uiAppRemoveFilter', {'name': label}),
                    onPressed: onRemove,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 48,
                    ),
                    icon: Icon(ApIcons.x, size: 16, color: ink),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
