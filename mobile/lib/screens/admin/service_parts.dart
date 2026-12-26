import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart';
import '../plan/plan_save.dart' show planUncertain;
import '../settings/settings_parts.dart';

typedef JobResult = ({NoticeKind kind, String text});

/// 信沒有寄成，或不知道有沒有寄出。這是真的會寄到別人信箱的動作，不能說錯。
JobResult mailProblem(Object error) {
  final reason = serverReason(error);
  if (reason != null) {
    return (
      kind: NoticeKind.bad,
      text: trKey('uiAppSendTestFailed', {
        // 伺服器在這裡寫的是環境變數的名稱，換成白話。
        'reason': reason.contains('EMAIL_PROVIDER_PRIMARY')
            ? trKey('uiAppSendTestNoMail')
            : reason,
      }),
    );
  }
  return planUncertain(error)
      ? (kind: NoticeKind.warn, text: trKey('uiAppSendTestUnsure'))
      : (kind: NoticeKind.bad, text: plainError(error));
}

/// 伺服器試過以後說的原因，例如「API 服務拒絕授權」。這時狀態碼也是 5xx，但伺服器
/// 知道結果，和沒收到回應不同。閘道的錯誤頁和伺服器自己出錯時是 null。
String? serverReason(Object error) => switch (error) {
  ApiException(:final statusCode, :final message)
      when statusCode >= 500 &&
          !message.contains('HTTP $statusCode') &&
          !message.startsWith('伺服器發生錯誤') =>
    message,
  _ => null,
};

/// 架站的人才需要看的設定名稱與指令，平常收起來。這些只能在主機上改，長按可以複製。
class HowTo extends StatefulWidget {
  const HowTo(this.text, {super.key, required this.names});

  final String text;
  final List<String> names;

  @override
  State<HowTo> createState() => _HowToState();
}

class _HowToState extends State<HowTo> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final quiet = ApType.body.copyWith(color: p.text2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MergeSemantics(
          child: Semantics(
            button: true,
            expanded: _open,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => setState(() => _open = !_open),
                borderRadius: BorderRadius.circular(ApCorner.control),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: ApLayout.touch),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          trKey('uiAdminHowTo'),
                          style: ApType.row.copyWith(color: p.accentText),
                        ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: _open ? .5 : 0,
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : ApTime.expand,
                        child: Icon(
                          ApIcons.chevronDown,
                          size: 18,
                          color: p.accentText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_open) ...[
          Text(widget.text, style: quiet),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final name in widget.names)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.surface2,
                    borderRadius: BorderRadius.circular(ApCorner.tag),
                  ),
                  child: SelectableText(
                    name,
                    style: ApType.sub.copyWith(color: p.text),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
