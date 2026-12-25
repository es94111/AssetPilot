import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ui/ui.dart';
import 'entry/start_cards.dart';
import 'transaction_form_screen.dart';

/// 使用教學：三張說明，每一張都可以直接去記一筆，隨時可以跳過。
///
/// 第一次登入、帳本還是空的時候自動打開（見 `entry/first_run.dart`），
/// 之後從「更多 → 使用教學」看。
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, this.first = false});

  /// 新的人第一次看，按鈕寫「記第一筆」。
  final bool first;

  static Route<void> route({bool first = false}) => MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => OnboardingScreen(first: first),
  );

  /// 從「更多 → 使用教學」手動開啟，蓋住底部的導覽。
  static Future<void> show(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push(route());

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  final _cards = startCards();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop();

  void _next() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(_page + 1);
    } else {
      _controller.nextPage(duration: ApTime.sheet, curve: ApTime.ease);
    }
  }

  /// 記完或取消都直接回到首頁，不用再看一次教學。
  void _add() => Navigator.of(context).pushReplacement<bool, void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const TransactionFormScreen(initialType: 'expense'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final last = _page == _cards.length - 1;
    final readOnly = ApiClient.instance.activeLedgerReadOnly;
    return Scaffold(
      backgroundColor: p.bg,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.center,
            colors: [p.pageTint, p.bg],
          ),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.only(bottom: 16),
          child: Column(
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: ApButton.text(
                    label: trKey('mobileLegacySkip'),
                    onPressed: _close,
                  ),
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _controller,
                  onPageChanged: (page) => setState(() => _page = page),
                  children: [
                    for (final (:picture, :title, :body) in _cards)
                      StartCard(picture: picture, title: title, body: body),
                  ],
                ),
              ),
              Semantics(
                liveRegion: true,
                label: trKey('uiEntrySteps', {
                  'step': _page + 1,
                  'total': _cards.length,
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < _cards.length; i++)
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          width: i == _page ? 20 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: i == _page ? p.text : p.lineStrong,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 408),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 唯讀帳本不能記帳，就不放記一筆。
                      readOnly
                          ? ApButton(
                              label: trKey('publicHomeStartUsing'),
                              large: true,
                              onPressed: _close,
                            )
                          : ApButton(
                              label: trKey(
                                widget.first
                                    ? 'uiAppStartFirst'
                                    : 'mobileLegacyAddTransaction',
                              ),
                              icon: ApIcons.plus,
                              large: true,
                              onPressed: _add,
                            ),
                      const SizedBox(height: 4),
                      ApButton.text(
                        label: last
                            ? trKey('uiAppStartLook')
                            : trKey('mobileLegacyNext'),
                        onPressed: last ? _close : _next,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
