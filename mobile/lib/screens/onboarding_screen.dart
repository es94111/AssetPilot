import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ui/ui.dart';
import 'entry/guide_center.dart';
import 'entry/start_cards.dart';
import 'transaction_form_screen.dart';

/// 使用教學：用一筆午餐串起交易、預算和報表，也能延伸看其他主題。
///
/// 第一次登入、帳本還是空的時候自動打開（見 `entry/first_run.dart`），
/// 之後從「更多 → 使用教學」看。
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    this.first = false,
    this.userId = '',
    this.isAdmin = false,
  });

  /// 新的人第一次看，按鈕寫「記第一筆」。
  final bool first;

  final String userId;
  final bool isAdmin;

  static Route<void> route({
    bool first = false,
    String userId = '',
    bool isAdmin = false,
  }) => ApPageRoute(
    fullscreenDialog: true,
    builder: (_) =>
        OnboardingScreen(first: first, userId: userId, isAdmin: isAdmin),
  );

  /// 從「更多 → 使用教學」手動開啟，蓋住底部的導覽。
  static Future<void> show(
    BuildContext context, {
    String userId = '',
    bool isAdmin = false,
  }) => Navigator.of(
    context,
    rootNavigator: true,
  ).push(route(userId: userId, isAdmin: isAdmin));

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with WidgetsBindingObserver {
  final _controller = PageController();
  int _page = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop();

  void _goTo(int page) {
    if (guideReduceMotion(context)) {
      _controller.jumpToPage(page);
    } else {
      _controller.animateToPage(
        page,
        duration: ApTime.sheet,
        curve: ApTime.ease,
      );
    }
  }

  void _showTopics() {
    final guide = ModalRoute.of(context);
    if (guide == null || !guide.isCurrent) return;
    final navigator = Navigator.of(context);
    navigator.push<void>(
      ApPageRoute(
        builder: (_) => GuideCenter(
          userId: widget.userId,
          isAdmin: widget.isAdmin,
          onReturnToGuide: () => navigator.popUntil((route) => route == guide),
        ),
      ),
    );
  }

  /// 記完或取消都直接回到原頁，不用再看一次教學。
  void _add() {
    if (ApiClient.instance.activeLedgerReadOnly ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    Navigator.of(context).pushReplacement<bool, void>(
      ApPageRoute(
        fullscreenDialog: true,
        builder: (_) => const TransactionFormScreen(initialType: 'expense'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final cards = startCards();
    final last = _page == cards.length - 1;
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
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    ApButton.text(
                      label: trKey('uiGuideMore'),
                      onPressed: _showTopics,
                    ),
                    ApButton.text(
                      label: trKey('mobileLegacySkip'),
                      onPressed: _close,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _controller,
                  physics: guideReduceMotion(context)
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  onPageChanged: (page) => setState(() => _page = page),
                  children: [
                    for (final (index, lesson) in cards.indexed)
                      StartCard(
                        key: ValueKey(lesson.example),
                        lesson: lesson,
                        active: index == _page,
                      ),
                  ],
                ),
              ),
              Semantics(
                liveRegion: true,
                label: trKey('uiEntrySteps', {
                  'step': _page + 1,
                  'total': cards.length,
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < cards.length; i++)
                        AnimatedContainer(
                          duration: guideReduceMotion(context)
                              ? Duration.zero
                              : ApTime.expand,
                          curve: ApTime.ease,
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
                      ValueListenableBuilder<bool>(
                        valueListenable:
                            ApiClient.instance.activeLedgerReadOnlyChanges,
                        builder: (context, readOnly, child) => readOnly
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
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (_page > 0)
                            ApButton.text(
                              label: trKey('uiGuidePrevious'),
                              onPressed: () => _goTo(_page - 1),
                            ),
                          const Spacer(),
                          ApButton.text(
                            label: last
                                ? trKey('uiAppStartLook')
                                : trKey('mobileLegacyNext'),
                            onPressed: last ? _close : () => _goTo(_page + 1),
                          ),
                        ],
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
