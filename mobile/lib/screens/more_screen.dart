import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ui/ui.dart';
import 'accounts_screen.dart';
import 'budgets_screen.dart';
import 'calendar/calendar_screen.dart';
import 'categories_screen.dart';
import 'changelog_screen.dart';
import 'entry/log_out.dart';
import 'ledger_screen.dart';
import 'offline_drafts_screen.dart';
import 'onboarding_screen.dart';
import 'plan/plan_screen.dart';
import 'recurring_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'stocks_screen.dart';
import 'transactions/tx_drafts.dart' show TxDraftCount, TxDraftWatcher;
import 'transactions/tx_tag_sheet.dart' show txOpenWeb;

/// 更多：全部功能，分組與順序和網頁相同。
/// 最上面是切換帳本和隱藏金額，最下面是登出。
class MoreScreen extends StatefulWidget {
  const MoreScreen({
    super.key,
    required this.onLoggedOut,
    required this.onLedgerChanged,
    this.pinnedDestinationIds = const [],
    this.onEditNavigation,
    this.onNavigate,
  });

  final VoidCallback onLoggedOut;
  final VoidCallback onLedgerChanged;

  /// 導覽列上已經有的頁面，點了直接切過去，不在「更多」裡再開一頁。
  final List<String> pinnedDestinationIds;
  final VoidCallback? onEditNavigation;
  final ValueChanged<String>? onNavigate;

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

/// 一個功能。[also] 是搜尋時也算符合的文字，例如搜尋「股利」會找到投資。
typedef _Tool = ({
  String key,
  IconData icon,
  List<String> also,
  bool web,
  VoidCallback open,
});

class _MoreScreenState extends State<MoreScreen> {
  String _query = '';
  bool _leaving = false;
  LedgerOption? _ledger;

  @override
  void initState() {
    super.initState();
    _loadLedger();
  }

  Future<void> _loadLedger() async {
    final api = ApiClient.instance;
    if (api.isPersonalLedger) return;
    final id = api.activeLedgerId;
    try {
      final rows = (await api.ledgers()).whereType<Map>().map(
        (row) => LedgerOption.fromJson(row.cast<String, dynamic>()),
      );
      final found = rows.where((ledger) => ledger.id == id).firstOrNull;
      if (mounted) setState(() => _ledger = found);
    } catch (_) {
      // 讀不到名稱時只寫「共用帳本」，不擋住其他功能。
    }
  }

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _logOut() async {
    await confirmLogOut(
      context,
      onStart: () => setState(() => _leaving = true),
      onLoggedOut: widget.onLoggedOut,
    );
    if (mounted) setState(() => _leaving = false);
  }

  _Tool _app(
    String key,
    IconData icon,
    Widget Function() page, {
    String? pin,
    List<String> also = const [],
  }) => (
    key: key,
    icon: icon,
    also: also,
    web: false,
    open: () {
      final go = widget.onNavigate;
      if (go != null && widget.pinnedDestinationIds.contains(pin)) {
        return go(pin!);
      }
      _push(page());
    },
  );

  _Tool _web(
    String key,
    IconData icon,
    String path, {
    List<String> also = const [],
  }) => (
    key: key,
    icon: icon,
    also: also,
    web: true,
    open: () => txOpenWeb(context, path),
  );

  /// 首頁、明細、投資要帶著目前的狀態開，交給導覽處理。
  List<_Tool> _tab(
    String id,
    String key,
    IconData icon, [
    List<String> also = const [],
  ]) => [
    if (widget.onNavigate case final go?)
      (key: key, icon: icon, also: also, web: false, open: () => go(id)),
  ];

  /// 投資的各個分頁。釘在導覽上時切到投資那一格，其他時候直接打開那一頁。
  _Tool _invest(StocksTab tab, String key, IconData icon) => _app(
    key,
    icon,
    () => StocksScreen(tab: tab),
    pin: tab == StocksTab.holdings ? 'stocks' : null,
    also: const ['uiShellNavInvest', 'featuresCommonStock'],
  );

  /// 分組與順序和網頁的「更多」相同；App 沒有的頁面集中在「在網頁版使用」。
  Map<String, List<_Tool>> _groups() => {
    'uxBookkeeping': [
      ..._tab('home', 'uiShellNavHome', ApIcons.house),
      ..._tab('transactions', 'uiShellTabsList', ApIcons.list, [
        'uiShellNavTransactions',
      ]),
      _app(
        'uiAppMoreCalendar',
        ApIcons.calendarDays,
        () => const CalendarScreen(),
      ),
      _app(
        'uiShellNavAccounts',
        ApIcons.wallet,
        () => const AccountsScreen(),
        pin: 'accounts',
        also: ['navAccounts'],
      ),
    ],
    'uiShellNavInvest': [
      _invest(StocksTab.holdings, 'uiShellTabsHoldings', ApIcons.chartPie),
      _invest(StocksTab.trades, 'uiShellTabsTrades', ApIcons.arrowLeftRight),
      _invest(StocksTab.dividends, 'uiShellTabsDividends', ApIcons.coins),
      _invest(StocksTab.profit, 'uiShellTabsRealized', ApIcons.trendingUp),
      _invest(StocksTab.plans, 'uiShellTabsPlans', ApIcons.calendarClock),
    ],
    'uiShellNavPlanning': [
      _app(
        'uiShellTabsBudget',
        ApIcons.piggyBank,
        () => const BudgetsScreen(),
        pin: 'budget',
      ),
      _app(
        'uiShellTabsGoals',
        ApIcons.target,
        () => const PlanScreen(tab: PlanTab.goals),
      ),
      _app(
        'uiShellTabsRecurring',
        ApIcons.repeat,
        () => const RecurringScreen(),
      ),
    ],
    'uiShellNavAnalysis': [
      _app(
        'uiShellTabsReports',
        ApIcons.chartColumn,
        () => const ReportsScreen(),
        pin: 'reports',
        also: ['navReports'],
      ),
    ],
    'uiShellNavSettings': [
      _app(
        'uiAppMoreSettings',
        ApIcons.settings,
        () => SettingsScreen(
          onLoggedOut: widget.onLoggedOut,
          onLedgerChanged: widget.onLedgerChanged,
        ),
        also: [
          'mobileLegacyTheme',
          'mobileLegacyCurrencySettings',
          'settingsAccountPasskeyTitle',
          'mobileLegacyLinkedAccounts',
          'mobileLegacySignedInDevices',
          'settingsAccountDeleteTitle',
          'mobileLegacyReportNotifications',
          'notificationCaptureTitle',
          'navAdmin',
        ],
      ),
      _app(
        'uiShellTabsCategories',
        ApIcons.shapes,
        () => const CategoriesScreen(),
        also: ['navCategories'],
      ),
    ],
    'uiAppMoreWeb': [
      _web('featuresInvoicesTitle', ApIcons.receiptText, '/finance/invoices'),
      _web('uiAppMoreReconcile', ApIcons.fileCheck, '/finance/reconciliation'),
      _web(
        'uiShellTabsPerformance',
        ApIcons.chartLine,
        '/stocks/performance',
        also: const ['uiShellNavInvest'],
      ),
      _web('uiShellTabsYearly', ApIcons.table2, '/finance/info-board'),
      _web(
        'uiReportsViewHeatmap',
        ApIcons.grid3x3,
        '/finance/reports?tab=heatmap',
      ),
      _web('uiShellTabsTags', ApIcons.tag, '/finance/tags'),
      _web('uiShellTabsAi', ApIcons.bot, '/settings/mcp'),
      _web('uiShellTabsApi', ApIcons.webhook, '/settings/api-integration'),
      _web('uiShellTabsTransfer', ApIcons.download, '/settings/export'),
    ],
    'uiShellMoreAbout': [
      (
        key: 'mobileLegacyGettingStarted',
        icon: ApIcons.bookOpen,
        also: const [],
        web: false,
        open: () => OnboardingScreen.show(context),
      ),
      _app('shellVersionInfo', ApIcons.history, () => const ChangelogScreen()),
      _web('uiShellMoreCredits', ApIcons.circleQuestionMark, '/api-credits'),
      _web('uiShellMorePrivacy', ApIcons.shieldCheck, '/privacy'),
      _web('uiShellMoreTerms', ApIcons.fileText, '/terms'),
      if (kDebugMode)
        (
          key: 'mobileLegacyTestSentryConfiguration',
          icon: ApIcons.bug,
          also: const [],
          web: false,
          open: _testSentry,
        ),
    ],
  };

  void _testSentry() {
    Sentry.metrics.count('verify_button_tapped', 1);
    Sentry.metrics.distribution(
      'verify_latency',
      187,
      unit: SentryMetricUnit.millisecond,
    );
    Sentry.logger.fmt.info('Test log from %s', ['Sentry']);
    throw StateError('This is test exception');
  }

  bool _matches(String key) =>
      trKey(key).toLowerCase().contains(_query.trim().toLowerCase());

  TxDraftCount _drafts = const TxDraftCount();

  @override
  Widget build(BuildContext context) => TxDraftWatcher(
    builder: (context, count) {
      _drafts = count;
      return _page(context);
    },
  );

  Widget _page(BuildContext context) {
    final quick = [
      if ([
        'ledgerSwitchTitle',
        'uiShellTabsLedgers',
        'uiAppLedgerShared',
      ].any(_matches))
        _ledgerRow(),
      if (_matches('uiAppHideAmounts'))
        ValueListenableBuilder(
          valueListenable: amountsHidden,
          builder: (_, hidden, _) => ApSwitchRow(
            title: trKey('uiAppHideAmounts'),
            subtitle: trKey('uiAppMoreHideHint'),
            value: hidden,
            onChanged: setAmountsHidden,
          ),
        ),
      if (_matches('offlineDraftsTitle') || _matches('uiAppTxDrafts'))
        if (_drafts.offline > 0) _draftRow(),
    ];
    final groups = [
      for (final MapEntry(:key, value: tools) in _groups().entries)
        (
          key: key,
          tools: [
            for (final tool in tools)
              if ([key, tool.key, ...tool.also].any(_matches)) tool,
          ],
        ),
    ].where((group) => group.tools.isNotEmpty);
    final logout = _matches('shellLogout');
    return ApScaffold(
      title: trKey('mobileLegacyMore'),
      actions: [
        if (widget.onEditNavigation != null)
          ApIconButton(
            icon: ApIcons.settings2,
            label: trKey('uxEditPrimaryNavigation'),
            onPressed: widget.onEditNavigation,
          ),
      ],
      body: LayoutBuilder(
        builder: (context, box) {
          final side = ((box.maxWidth - ApLayout.form) / 2).clamp(
            0.0,
            double.infinity,
          );
          return ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              side + 16,
              4,
              side + 16,
              ApScaffold.bottomPadding(context),
            ),
            children: [
              ApSearchField(
                label: trKey('uxFindTool'),
                onChanged: (value) => setState(() => _query = value),
              ),
              if (quick.isNotEmpty) ...[
                const SizedBox(height: 16),
                ApCard.rows(dividerInset: 16, rows: quick),
              ],
              for (final group in groups) ...[
                const SizedBox(height: 16),
                _GroupCard(
                  title: trKey(group.key),
                  hint: group.key == 'uiAppMoreWeb'
                      ? trKey('uiAppMoreWebHint')
                      : null,
                  tools: group.tools,
                ),
              ],
              if (logout) ...[
                const SizedBox(height: 24),
                ApButton.outline(
                  label: trKey('shellLogout'),
                  icon: ApIcons.logOut,
                  large: true,
                  busy: _leaving,
                  onPressed: _logOut,
                ),
              ],
              if (quick.isEmpty && groups.isEmpty && !logout)
                Padding(
                  padding: const EdgeInsets.only(top: 32),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      trKey('uxNoToolMatches'),
                      textAlign: TextAlign.center,
                      style: ApType.body.copyWith(color: context.ap.text2),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// 還沒送出的帳，包含其他帳本的。沒有時不佔位置。
  Widget _draftRow() => ApRow(
    title: trKey('offlineDraftsTitle'),
    subtitle: [
      _drafts.unposted > 0
          ? trKey('uiAppTxDraftWaiting', {'count': _drafts.unposted})
          : trKey('uiAppTxDraftPhotos', {'count': _drafts.photosOnly}),
      if (_drafts.places.isNotEmpty) _drafts.places,
    ].join('\n'),
    chevron: true,
    onTap: () => _push(const OfflineDraftsScreen()),
  );

  Widget _ledgerRow() {
    final api = ApiClient.instance;
    final name =
        _ledger?.displayName ??
        trKey(api.isPersonalLedger ? 'ledgerPersonal' : 'uiAppLedgerShared');
    return ApRow(
      title: trKey('ledgerSwitchTitle'),
      subtitle: api.activeLedgerReadOnly
          ? trKey('uiAppMoreLedgerReadOnly', {'name': name})
          : name,
      chevron: true,
      onTap: () => _push(LedgerScreen(onLedgerChanged: widget.onLedgerChanged)),
    );
  }
}

/// 一組功能。窄畫面兩欄、寬畫面四欄，字放大時改成一欄。
class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.title, this.hint, required this.tools});

  final String title;

  /// 整組都會打開瀏覽器時，標題下說一次就好，不必每一格都放圖示。
  final String? hint;
  final List<_Tool> tools;

  @override
  Widget build(BuildContext context) => ApCard(
    padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
          child: Semantics(
            header: true,
            child: Text(title, style: ApType.section),
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            child: Text(
              hint!,
              style: ApType.sub.copyWith(color: context.ap.text2),
            ),
          ),
        LayoutBuilder(
          builder: (context, box) {
            final least = MediaQuery.textScalerOf(context).scale(150);
            final fits = box.maxWidth ~/ least;
            final columns = fits >= 4 ? 4 : fits.clamp(1, 2);
            return Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final tool in tools)
                  SizedBox(
                    width: box.maxWidth / columns,
                    child: _ToolButton(tool, showsLink: hint == null),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}

class _ToolButton extends StatelessWidget {
  const _ToolButton(this.tool, {required this.showsLink});

  final _Tool tool;
  final bool showsLink;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return MergeSemantics(
      child: Semantics(
        button: !tool.web,
        link: tool.web,
        child: InkWell(
          onTap: tool.open,
          borderRadius: BorderRadius.circular(ApCorner.control),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: ApLayout.touch),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
              child: Row(
                children: [
                  Icon(tool.icon, size: 20, color: p.text2),
                  const SizedBox(width: 10),
                  Expanded(child: Text(trKey(tool.key), style: ApType.row)),
                  if (tool.web && showsLink) ...[
                    const SizedBox(width: 2),
                    Icon(ApIcons.externalLink, size: 14, color: p.text3),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
