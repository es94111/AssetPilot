import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../entry/log_out.dart';
import 'confirm_identity.dart';
import 'settings_act.dart';

/// 有底色的說明。[ActProblem] 用紅色，要先知道的事用琥珀色。
class SettingNotice extends StatelessWidget {
  const SettingNotice(
    this.text, {
    super.key,
    this.title,
    this.kind = NoticeKind.warn,
    this.action,
    this.live = false,
  });

  /// 要先看到的重點，寫成粗體。
  final String? title;
  final String text;
  final NoticeKind kind;
  final Widget? action;

  /// 剛出現的要馬上朗讀。
  final bool live;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final (background, ink, icon) = switch (kind) {
      NoticeKind.info => (p.surface2, p.text2, ApIcons.info),
      NoticeKind.good => (p.surface2, p.income, ApIcons.circleCheck),
      NoticeKind.warn => (p.warnSoft, p.warn, ApIcons.triangleAlert),
      NoticeKind.bad => (p.dangerSoft, p.danger, ApIcons.circleAlert),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(ApCorner.control),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 20, color: ink),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  container: true,
                  liveRegion: live,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        if (title case final title?)
                          TextSpan(
                            text: text.isEmpty ? title : '$title\n',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        TextSpan(text: text),
                      ],
                    ),
                    style: ApType.body.copyWith(color: p.text),
                  ),
                ),
                if (action != null) ...[const SizedBox(height: 8), action!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum NoticeKind { info, good, warn, bad }

/// 沒有做成的原因。要先確認是本人時，直接給確認的按鈕，填好的內容都留著。
class ProblemNotice extends StatefulWidget {
  const ProblemNotice(this.problem, {super.key});

  final ActProblem problem;

  @override
  State<ProblemNotice> createState() => _ProblemNoticeState();
}

class _ProblemNoticeState extends State<ProblemNotice> {
  /// 確認過了，請他再按一次原本的按鈕。
  bool _confirmed = false;

  Future<void> _confirm() async {
    final yes = await confirmIdentity(context);
    if (mounted && yes) setState(() => _confirmed = true);
  }

  @override
  void didUpdateWidget(ProblemNotice old) {
    super.didUpdateWidget(old);
    if (old.problem != widget.problem) _confirmed = false;
  }

  @override
  void initState() {
    super.initState();
    // 字放得很大時會出現在看不到的地方，捲到看得見。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || Scrollable.maybeOf(context) == null) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) => SettingNotice(
    _confirmed ? trKey('settingsAccountReauthConfirmed') : widget.problem.text,
    kind: _confirmed ? NoticeKind.good : NoticeKind.bad,
    live: true,
    action: widget.problem.signInAgain && !_confirmed
        ? ApButton.outline(
            label: trKey('settingsAccountReauthRelogin'),
            onPressed: _confirm,
          )
        : null,
  );
}

/// 登出後回到登入頁。草稿的提醒和平常登出一樣。
Future<void> signInAgain(BuildContext context) =>
    confirmLogOut(context, onStart: () {}, onLoggedOut: () {});

/// 一組裡的資料讀不到。
class UnreadNotice extends StatelessWidget {
  const UnreadNotice(this.text, {super.key, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SettingNotice(
    text,
    live: true,
    action: ApButton.outline(label: trKey('uiAppRetry'), onPressed: onRetry),
  );
}
