import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../platform/invite_link.dart' show inviteUrl;
import '../../platform/share_text.dart';
import '../../ui/ui.dart';

/// 邀請好了，跟對方說一聲：可以用 LINE 傳、複製，或用手機的分享選單。
///
/// 傳出去的網址不帶權杖，只有用 [email] 登入的人能加入，所以轉傳也沒關係。
class InviteShare extends StatefulWidget {
  const InviteShare({super.key, required this.ledgerName, required this.email});

  final String ledgerName, email;

  @override
  State<InviteShare> createState() => _InviteShareState();
}

class _InviteShareState extends State<InviteShare> {
  /// 按下去以後的結果，面板開著時看不到頁面下面的提示，所以寫在這裡。
  bool? _copied;

  String get _text => trKey('uiLedgersShareText', {
    'ledger': widget.ledgerName,
    'email': widget.email,
    'url': inviteUrl,
  });

  Future<void> _copy() async {
    final done = await copyText(_text);
    if (mounted) setState(() => _copied = done);
  }

  /// 打不開就改成複製，至少能自己貼過去。
  Future<void> _send(Future<bool> Function(String text) open) async {
    if (!await open(_text)) await _copy();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final quiet = ApType.body.copyWith(color: p.text2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          trKey('uiLedgersShareLabel'),
          style: ApType.body.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: p.surface2,
            borderRadius: BorderRadius.circular(ApCorner.control),
          ),
          child: SelectableText(
            _text,
            style: DefaultTextStyle.of(context).style
                .merge(ApType.body)
                .copyWith(color: p.text),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ApButton(
              label: trKey('uiLedgersShareLine'),
              icon: ApIcons.messageCircle,
              onPressed: () => _send(shareToLine),
            ),
            ApButton.outline(
              label: trKey('uiLedgersShareCopy'),
              icon: _copied == true ? ApIcons.check : null,
              onPressed: _copy,
            ),
            Builder(
              builder: (button) => ApButton.text(
                label: trKey('uiLedgersShareMore'),
                onPressed: () => _send(
                  (text) => shareText(text, from: screenRectOf(button)),
                ),
              ),
            ),
          ],
        ),
        if (_copied case final copied?) ...[
          const SizedBox(height: 4),
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              trKey(copied ? 'uiLedgersShareCopied' : 'uiAppApiCopyFailed'),
              style: ApType.body.copyWith(color: copied ? p.text : p.danger),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Text(trKey('uiLedgersShareSafe'), style: quiet),
      ],
    );
  }
}
