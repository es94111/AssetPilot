import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 鍵盤上方的一行訊息：接續上次、剛記好的一筆、沒有存成的原因。
class AddNotice {
  const AddNotice(
    this.text, {
    this.error = false,
    this.action,
    this.onAction,
    this.blankOnly = false,
    this.currency = false,
  });

  final String text;
  final bool error;
  final String? action;
  final VoidCallback? onAction;

  /// 開始輸入新的內容後就收起來。
  final bool blankOnly;

  /// 說的是幣別換了，改回去或再換之後就收起來。
  final bool currency;
}

class NoticeBar extends StatelessWidget {
  const NoticeBar({super.key, required this.notice, required this.onClose});

  final AddNotice notice;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final ink = notice.error ? p.danger : p.text;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Semantics(
        liveRegion: true,
        container: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: notice.error ? p.dangerSoft : p.surface2,
            borderRadius: BorderRadius.circular(ApCorner.control),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: ApLayout.touch),
            child: Row(
              children: [
                const SizedBox(width: 12),
                if (notice.error) ...[
                  Icon(ApIcons.circleAlert, size: 18, color: ink),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      notice.text,
                      style: ApType.body.copyWith(color: ink),
                    ),
                  ),
                ),
                if (notice.onAction != null)
                  ApButton.text(
                    label: notice.action!,
                    onPressed: notice.onAction,
                  ),
                ApIconButton(
                  icon: ApIcons.x,
                  label: trKey('commonClose'),
                  color: p.text2,
                  onPressed: onClose,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
