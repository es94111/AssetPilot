import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../theme.dart';

class _Slide {
  final IconData icon;
  final String title;
  final String body;
  const _Slide(this.icon, this.title, this.body);
}

/// 教學投影片內容（對齊底部導覽：首頁／記帳／股票／更多）。
List<_Slide> get _slides => <_Slide>[
  _Slide(
    Icons.account_balance_wallet_outlined,
    trKey('mobileLegacyWelcomeToAssetpilot'),
    trKey(
      'mobileLegacyYourPersonalFinanceCompanionForTransactionsBudgetsTaiwan',
    ),
  ),
  _Slide(
    Icons.receipt_long_outlined,
    trKey('mobileLegacyLogTransactionsInSeconds'),
    trKey('uxEmptyLedgerHint'),
  ),
  _Slide(
    Icons.dashboard_outlined,
    trKey('mobileLegacySeeYourCompleteCashFlow'),
    trKey('mobileLegacyHomeShowsMonthlyIncomeExpensesNetCashFlow'),
  ),
  _Slide(
    Icons.trending_up_outlined,
    trKey('mobileLegacyTrackTaiwanStocks'),
    trKey('mobileLegacyAddATickerSuchAs2330OnThe'),
  ),
  _Slide(
    Icons.menu,
    trKey('mobileLegacyBudgetsReportsAndMore'),
    trKey('mobileLegacyUseMoreToSetMonthlyBudgetsViewReports'),
  ),
];

/// 第一次使用引導：全螢幕可滑動的教學投影片。
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  /// 從「更多 → 使用教學」手動開啟。
  static Future<void> show(BuildContext context) => _push(context);

  static Future<void> _push(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => OnboardingScreen(),
    ),
  );

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  bool get _isLast => _page == _slides.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_isLast) {
      Navigator.of(context).pop();
    } else if (apReduceMotion(context)) {
      _controller.jumpToPage(_page + 1);
    } else {
      _controller.nextPage(duration: ApMotion.base, curve: ApMotion.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = apTokens(context);
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: tokens.pageGradient,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(trKey('mobileLegacySkip')),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemCount: _slides.length,
                  itemBuilder: (context, i) {
                    final s = _slides[i];
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 128,
                            height: 128,
                            decoration: BoxDecoration(
                              color: cs.primaryContainer,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              s.icon,
                              size: 64,
                              color: cs.onPrimaryContainer,
                            ),
                          ),
                          SizedBox(height: 36),
                          Text(
                            s.title,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 16),
                          Text(
                            s.body,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: cs.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Semantics(
                label: MaterialLocalizations.of(context)
                    .tabLabel(tabIndex: _page + 1, tabCount: _slides.length),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (int i = 0; i < _slides.length; i++)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: i == _page ? 16 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i == _page ? cs.primary : cs.outlineVariant,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _next,
                    child: Text(
                      _isLast
                          ? trKey('publicHomeStartUsing')
                          : trKey('mobileLegacyNext'),
                    ),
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
