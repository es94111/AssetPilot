import 'package:material_ui/material_ui.dart';

import '../../brand.dart';
import '../../ui/ui.dart';

/// 用別家帳號登入的按鈕。底色不透明，放在天空上標誌與字都清楚。
///
/// 尺寸和 `ApButton(large: true)` 相同，只是圖示是別家的標誌。
class ProviderButton extends StatelessWidget {
  const ProviderButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.brand,
    this.icon,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final ApIconName? brand;
  final IconData? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return TextButton(
      onPressed: busy ? null : onPressed,
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(p.surface),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? p.text3 : p.text,
        ),
        overlayColor: WidgetStatePropertyAll(p.text.withValues(alpha: .08)),
        side: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? BorderSide(color: p.focus, width: 2)
              : BorderSide(color: p.lineStrong),
        ),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(44, 56)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        ),
        textStyle: WidgetStatePropertyAll(
          Theme.of(context).textTheme.labelLarge
              ?.copyWith(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: p.text3),
            )
          else if (brand != null)
            ApIcon(brand!, size: 20)
          else
            Icon(icon, size: 20),
          const SizedBox(width: 8),
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      ),
    );
  }
}
