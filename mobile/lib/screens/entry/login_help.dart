import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import '../transactions/tx_tag_sheet.dart' show txOpenWeb;

/// 第一次來的人能不能自己建立帳號，讀到伺服器的設定才知道。
enum LoginFirstTime { open, list, closed }

/// 「登不進去？」。平常收起來，內容和網頁的登入頁相同，最後多一項 App 連到哪裡。
class LoginHelp extends StatefulWidget {
  const LoginHelp({
    super.key,
    required this.firstTime,
    required this.host,
    required this.edition,
  });

  /// 還沒讀到設定時是 null，就不寫。
  final LoginFirstTime? firstTime;

  /// 伺服器的網域。固定在程式裡，這裡只讓人確認，不能改。
  final String host;

  /// 這是哪一個平台的 App。
  final String edition;

  @override
  State<LoginHelp> createState() => _LoginHelpState();
}

class _LoginHelpState extends State<LoginHelp> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final sky = ApSkyScope.of(context);
    final p = context.ap;
    final still = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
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
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            trKey('uiEntryLoginStuck'),
                            style: ApType.row.copyWith(color: sky.text),
                          ),
                        ),
                        const SizedBox(width: 4),
                        AnimatedRotation(
                          turns: _open ? .5 : 0,
                          duration: still ? Duration.zero : ApTime.expand,
                          child: Icon(
                            ApIcons.chevronDown,
                            size: 18,
                            color: sky.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: ApCard.rows(
              dividerInset: 16,
              rows: [
                // 救回帳號一定要建立新的 Passkey，只有網站的網域能建立。復原碼驗證後的
                // 憑證也只留在驗證的那一邊，不能先在 App 輸入再交給瀏覽器，所以整段都在網頁做。
                Semantics(
                  link: true,
                  child: InkWell(
                    onTap: () => txOpenWeb(context, '/login/recovery'),
                    child: _Item(
                      title: trKey('uiEntryLoginRecoverTitle'),
                      hint: trKey('uiEntryLoginRecoverHint'),
                      color: p.accentText,
                      trailing: Icon(
                        ApIcons.externalLink,
                        size: 18,
                        color: p.accentText,
                      ),
                    ),
                  ),
                ),
                if (widget.firstTime case final firstTime?)
                  _Item(
                    title: trKey('uiEntryLoginFirstTitle'),
                    hint: trKey(switch (firstTime) {
                      LoginFirstTime.open => 'uiEntryLoginFirstOpen',
                      LoginFirstTime.list => 'uiEntryLoginFirstList',
                      LoginFirstTime.closed => 'uiEntryLoginFirstClosed',
                    }),
                  ),
                _Item(
                  title: trKey('uiEntryLoginPasskeyTitle'),
                  hint: trKey('uiEntryLoginPasskeyHint'),
                ),
                _Item(
                  title: trKey('uiEntryLoginAskTitle'),
                  hint: trKey('uiEntryLoginAskHint'),
                ),
                _Item(
                  title: trKey('uiAppEntryServerTitle'),
                  hint:
                      '${trKey('uiAppEntryServerHint', {'host': widget.host})}\n'
                      '${widget.edition}',
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.title,
    required this.hint,
    this.color,
    this.trailing,
  });

  final String title;
  final String hint;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: ApType.row.copyWith(color: color ?? p.text),
                  ),
                  Text(hint, style: ApType.body.copyWith(color: p.text2)),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );
  }
}
