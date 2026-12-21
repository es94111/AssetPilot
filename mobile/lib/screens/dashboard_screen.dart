import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../app_widget_sync.dart';
import '../brand.dart';
import '../format.dart';
import '../models.dart';
import '../home_preferences.dart';
import '../platform/widget_snapshot_service.dart';
import '../widgets.dart';
import '../l10n.dart';
import '../theme.dart';
import 'transaction_form_screen.dart';
import 'transaction_detail_screen.dart';
import 'transactions_screen.dart';
import 'reports_screen.dart';

class DashboardScreen extends StatefulWidget {
  final VoidCallback? onTransactionsChanged;
  final int transactionsRevision;
  final String preferenceUserId;

  const DashboardScreen({
    super.key,
    this.onTransactionsChanged,
    this.transactionsRevision = 0,
    this.preferenceUserId = '',
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _preferenceStore = const HomePreferenceStore();
  HomeLayoutPreference _homeLayout = HomeLayoutPreference.defaults();
  late DateTime _month;
  late Future<Dashboard> _future;
  // Bumped on every dashboard reload so widgets with their own data (the
  // heatmap) refresh together with the summary and categories.
  int _dataRevision = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _future = _load(_yearMonth(_month));
    unawaited(_loadHomeLayout(widget.preferenceUserId));
  }

  Future<void> _loadHomeLayout(String userId) async {
    final layout = await _preferenceStore.loadHomeLayout(
      userId: userId,
      loadLegacyLayout: () async {
        final preference = await ApiClient.instance.dashboardLayoutPreference();
        return legacyDashboardLayoutFromPreferenceResponse(preference);
      },
    );
    if (mounted && widget.preferenceUserId == userId) {
      setState(() => _homeLayout = layout);
    }
  }

  Future<void> _editHome() async {
    if (widget.preferenceUserId.trim().isEmpty) return;
    final layout = await showDialog<HomeLayoutPreference>(
      context: context,
      builder: (_) => _HomeLayoutEditor(initial: _homeLayout),
    );
    if (layout == null) return;
    await _preferenceStore.saveHomeLayout(
      layout,
      userId: widget.preferenceUserId,
    );
    if (mounted) setState(() => _homeLayout = layout);
  }

  static String _yearMonth(DateTime month) =>
      '${month.year}-${month.month.toString().padLeft(2, '0')}';

  String get _ym => _yearMonth(_month);

  Future<Dashboard> _load(String yearMonth) async {
    final json = await ApiClient.instance.dashboard(yearMonth);
    final dashboard = Dashboard.fromJson(json);
    // 桌面小工具與背景 Worker 只反映個人帳本（issue #281）：切到共享帳本時不覆寫
    // 小工具快照，否則會把共享帳本數字與個人快取混在一起。
    if (ApiClient.instance.activeLedgerId.isEmpty) {
      await AppWidgetSync.updateDashboard(dashboard);
      // iOS WidgetKit 摘要快照（快速記帳 + 本月收支摘要）。
      // 同樣只反映個人帳本，避免共享帳本數字與個人快取混在一起。
      unawaited(
        WidgetSnapshotService.updateFromDashboard(
          dashboard,
          isPersonalLedger: true,
        ),
      );
      unawaited(_refreshSecondaryWidgetSnapshots(yearMonth));
    }
    return dashboard;
  }

  Future<void> _refreshSecondaryWidgetSnapshots(String yearMonth) async {
    try {
      final api = ApiClient.instance;
      final stocksJson = await api.stocks();
      await AppWidgetSync.updatePortfolio(
        PortfolioSummary.fromJson(
          (stocksJson['portfolioSummary'] as Map? ?? {})
              .cast<String, dynamic>(),
        ),
      );

      final rawBudgets = await api.budgets(yearMonth);
      final rawCategories = await api.categories();
      final rawRecurring = await api.recurring();
      final rawAccounts = await api.accounts();
      final budgets = rawBudgets
          .map((e) => Budget.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      final categories = rawCategories
          .map((e) => Category.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      final recurring = rawRecurring
          .map((e) => Recurring.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      final accounts = rawAccounts
          .map((e) => Account.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      final categoryNames = {
        for (final category in categories) category.id: category.name,
      };
      final accountNames = {
        for (final account in accounts) account.id: account.name,
      };
      await AppWidgetSync.updateBudgetAlerts(
        yearMonth: yearMonth,
        budgets: budgets,
        categoryNames: categoryNames,
      );
      await AppWidgetSync.updateRecurringReminders(
        recurring: recurring,
        categoryNames: categoryNames,
        accountNames: accountNames,
        accounts: accounts,
      );
    } catch (_) {
      // 第二批小工具的背景同步失敗不應影響 Dashboard 顯示。
    }
  }

  void _reload() {
    final yearMonth = _ym;
    setState(() {
      _dataRevision++;
      _future = _load(yearMonth);
    });
  }

  void _shiftMonth(int delta) {
    final nextMonth = DateTime(_month.year, _month.month + delta);
    final yearMonth = _yearMonth(nextMonth);
    setState(() {
      _month = nextMonth;
      _future = _load(yearMonth);
    });
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.transactionsRevision != oldWidget.transactionsRevision) {
      _dataRevision++;
      _future = _load(_ym);
    }
    if (widget.preferenceUserId != oldWidget.preferenceUserId) {
      unawaited(_loadHomeLayout(widget.preferenceUserId));
    }
  }

  void _openCashFlow(CashFlowType type) {
    final filter = (month: _month, type: type);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionsScreen(
          initialCashFlow: filter,
          onTransactionsChanged: widget.onTransactionsChanged ?? _reload,
        ),
      ),
    );
  }

  void _openDate(String date) {
    final day = DateTime.parse(date);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionsScreen(
          initialDateFrom: day,
          initialDateTo: day,
          onTransactionsChanged: widget.onTransactionsChanged ?? _reload,
        ),
      ),
    );
  }

  void _openCategory(String categoryId) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionsScreen(
          initialCashFlow: (month: _month, type: CashFlowType.expense),
          initialCategoryId: categoryId,
          categorySourceReport: true,
          onTransactionsChanged: widget.onTransactionsChanged ?? _reload,
        ),
      ),
    );
  }

  void _openRecentTransaction(Txn transaction) {
    unawaited(_pushRecentTransactionDetail(transaction));
  }

  void _openAllTransactions() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionsScreen(
          transactionsRevision: widget.transactionsRevision,
          onTransactionsChanged: widget.onTransactionsChanged ?? _reload,
        ),
      ),
    );
  }

  Future<void> _pushRecentTransactionDetail(Txn transaction) async {
    final accountNames = <String, String>{};
    try {
      for (final raw in await ApiClient.instance.accounts()) {
        final account = Account.fromJson((raw as Map).cast<String, dynamic>());
        accountNames[account.id] = account.name;
      }
    } catch (_) {
      // The detail can still open if the optional account lookup is unavailable.
    }
    if (!mounted) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionDetailScreen(
          transaction: transaction,
          categoryName: transaction.catName ?? trKey('dashboardUncategorized'),
          accountName: accountNames[transaction.accountId] ?? '',
          transferAccountName: accountNames[transaction.toAccountId] ?? '',
        ),
      ),
    );
  }

  Widget _homeModule(String id, Dashboard dashboard) => switch (id) {
    'summary' => _CashFlowSummary(d: dashboard, onOpen: _openCashFlow),
    'heatmap' => _MonthlyExpenseHeatmap(
      month: _month,
      refreshRevision: _dataRevision,
      onOpenDate: _openDate,
    ),
    'categories' => _CategoryPie(
      nodes: dashboard.catBreakdown,
      onOpenCategory: _openCategory,
    ),
    'recent' => _RecentTransactions(
      transactions: dashboard.recent,
      onShowAll: _openAllTransactions,
      onOpen: _openRecentTransaction,
    ),
    'assets' => _AssetBalances(d: dashboard),
    _ => const SizedBox.shrink(),
  };

  void _openReports() {
    final month = _month;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReportsScreen(
          initialRange: DateTimeRange(
            start: DateTime(month.year, month.month, 1),
            end: DateTime(month.year, month.month + 1, 0),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canRecord = !ApiClient.instance.activeLedgerReadOnly;
    final size = MediaQuery.sizeOf(context);
    final inToolbar =
        size.shortestSide < 600 ||
        MediaQuery.textScalerOf(context).scale(16) >= 20;

    return Scaffold(
      appBar: AppBar(
        title: Text(trKey('dashboardTitle')),
        actions: [
          IconButton(
            tooltip: trKey('dashboardPersonalizeTrigger'),
            onPressed: widget.preferenceUserId.trim().isEmpty
                ? null
                : _editHome,
            icon: const Icon(Icons.dashboard_customize_outlined),
          ),
          if (canRecord && inToolbar)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: ApSpace.lg),
              child: RecordButton(onPressed: _openNewTxn, inline: true),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: _MonthSelector(
            label: _ym,
            onPrev: () => _shiftMonth(-1),
            onNext: () => _shiftMonth(1),
          ),
        ),
      ),
      floatingActionButton: canRecord && !inToolbar
          ? RecordButton(onPressed: _openNewTxn)
          : null,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (details) {
          final velocity = details.primaryVelocity;
          if (velocity == null) return;
          // 右滑切換至上個月，左滑切換至下個月
          if (velocity > 250) {
            _shiftMonth(-1);
          } else if (velocity < -250) {
            _shiftMonth(1);
          }
        },
        child: AsyncView<Dashboard>(
          key: ValueKey(_ym),
          future: _future,
          onRetry: _reload,
          loadingBuilder: (_) => ListView(
            padding: const EdgeInsets.fromLTRB(
              ApSpace.xl,
              ApSpace.lg,
              ApSpace.xl,
              ApSpace.xxl,
            ),
            children: const [SkeletonSummary()],
          ),
          builder: (context, d) => RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                ApSpace.xl,
                ApSpace.md,
                ApSpace.xl,
                ApSpace.xxl,
              ),
              children: [
                if (ApiClient.instance.activeLedgerReadOnly)
                  Padding(
                    padding: const EdgeInsets.only(bottom: ApSpace.sm),
                    child: Text(trKey('ledgerReadOnlyNotice')),
                  ),
                for (final id in _homeLayout.moduleOrder)
                  if (_homeLayout.isVisible(id)) ...[
                    KeyedSubtree(
                      key: ValueKey('home-$id'),
                      child: _homeModule(id, d),
                    ),
                    const SizedBox(height: ApSpace.md),
                  ],
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: _openReports,
                    icon: const ApIcon(ApIconName.report, size: 20),
                    label: Text(trKey('uxViewReports')),
                  ),
                ),
                const SizedBox(height: 72),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openNewTxn() async {
    if (ApiClient.instance.activeLedgerReadOnly) return;
    final changed = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(builder: (_) => const TransactionFormScreen()),
    );
    if (changed != true || !mounted) return;
    final onChanged = widget.onTransactionsChanged;
    if (onChanged == null) {
      _reload();
    } else {
      onChanged();
    }
  }
}

class _MonthSelector extends StatelessWidget {
  final String label;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  const _MonthSelector({
    required this.label,
    required this.onPrev,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ApSpace.sm),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: trKey('dashboardFiltersPreviousMonth'),
            onPressed: onPrev,
            icon: const Icon(Icons.chevron_left),
          ),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: ApSpace.md,
                vertical: ApSpace.xs,
              ),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: ApRadius.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ApIcon(ApIconName.calendar, size: 18),
                  const SizedBox(width: ApSpace.sm),
                  Flexible(
                    child: AnimatedTextSwap(
                      text: label,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: trKey('dashboardFiltersNextMonth'),
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

class _HomeLayoutEditor extends StatefulWidget {
  final HomeLayoutPreference initial;
  const _HomeLayoutEditor({required this.initial});

  @override
  State<_HomeLayoutEditor> createState() => _HomeLayoutEditorState();
}

class _HomeLayoutEditorState extends State<_HomeLayoutEditor> {
  late HomeLayoutPreference _draft = widget.initial;

  String _label(String id) => switch (id) {
    'summary' => trKey('dashboardPersonalizeModulesSummary'),
    'heatmap' => trKey('dashboardPersonalizeModulesHeatmap'),
    'categories' => trKey('dashboardPersonalizeModulesSpending'),
    'recent' => trKey('dashboardPersonalizeModulesRecent'),
    'assets' => trKey('dashboardPersonalizeModulesAssets'),
    _ => id,
  };

  void _toggle(String id) => setState(() {
    final hidden = {..._draft.hiddenModules};
    if (!hidden.add(id)) hidden.remove(id);
    _draft = HomeLayoutPreference(
      moduleOrder: _draft.moduleOrder,
      hiddenModules: hidden,
    );
  });

  void _move(String id, int delta) => setState(() {
    final order = [..._draft.moduleOrder];
    final index = order.indexOf(id);
    final target = index + delta;
    if (target < 0 || target >= order.length) return;
    final current = order[index];
    order[index] = order[target];
    order[target] = current;
    _draft = HomeLayoutPreference(
      moduleOrder: order,
      hiddenModules: _draft.hiddenModules,
    );
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(trKey('dashboardPersonalizeTitle')),
    content: SizedBox(
      width: double.maxFinite,
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: _draft.moduleOrder.length,
        itemBuilder: (context, index) {
          final id = _draft.moduleOrder[index];
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Checkbox(
              value: _draft.isVisible(id),
              onChanged: (_) => _toggle(id),
            ),
            title: Text(_label(id)),
            trailing: SizedBox(
              width: 88,
              child: Row(
                children: [
                  IconButton(
                    tooltip: trKey('uxPrimaryNavigationMoveUp', {
                      'name': _label(id),
                    }),
                    onPressed: index == 0 ? null : () => _move(id, -1),
                    icon: const Icon(Icons.arrow_upward, size: 18),
                  ),
                  IconButton(
                    tooltip: trKey('uxPrimaryNavigationMoveDown', {
                      'name': _label(id),
                    }),
                    onPressed: index == _draft.moduleOrder.length - 1
                        ? null
                        : () => _move(id, 1),
                    icon: const Icon(Icons.arrow_downward, size: 18),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () =>
            setState(() => _draft = HomeLayoutPreference.defaults()),
        child: Text(trKey('dashboardPersonalizeReset')),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(trKey('commonCancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _draft),
        child: Text(trKey('dashboardPersonalizeApply')),
      ),
    ],
  );
}

class _MonthlyExpenseHeatmap extends StatefulWidget {
  final DateTime month;
  final int refreshRevision;
  final ValueChanged<String> onOpenDate;
  const _MonthlyExpenseHeatmap({
    required this.month,
    required this.refreshRevision,
    required this.onOpenDate,
  });

  @override
  State<_MonthlyExpenseHeatmap> createState() => _MonthlyExpenseHeatmapState();
}

class _MonthlyExpenseHeatmapState extends State<_MonthlyExpenseHeatmap> {
  late Future<Map<String, num>> _future = _load();
  // Keep showing the last loaded month while a refresh is in flight.
  Map<String, num> _lastDaily = const {};
  String? _previewedDate;

  String _date(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  void _onDateTap(String date) {
    if (_previewedDate == date) {
      setState(() => _previewedDate = null);
      widget.onOpenDate(date);
      return;
    }
    setState(() => _previewedDate = date);
  }

  Future<Map<String, num>> _load() async {
    final start = DateTime(widget.month.year, widget.month.month, 1);
    final end = DateTime(widget.month.year, widget.month.month + 1, 0);
    final response = await ApiClient.instance.reports(
      type: 'expense',
      from: _date(start),
      to: _date(end),
    );
    final raw = response['dailyMap'];
    final daily = raw is! Map
        ? const <String, num>{}
        : {
            for (final entry in raw.entries)
              if (entry.key is String && entry.value is num)
                entry.key as String: entry.value as num,
          };
    _lastDaily = daily;
    return daily;
  }

  @override
  void didUpdateWidget(covariant _MonthlyExpenseHeatmap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final monthChanged =
        oldWidget.month.year != widget.month.year ||
        oldWidget.month.month != widget.month.month;
    if (monthChanged) _previewedDate = null;
    if (monthChanged || oldWidget.refreshRevision != widget.refreshRevision) {
      _future = _load();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, num>>(
    future: _future,
    builder: (context, snapshot) {
      final daily = snapshot.data ?? _lastDaily;
      final max = daily.values.fold<num>(
        0,
        (value, amount) => amount > value ? amount : value,
      );
      final start = DateTime(widget.month.year, widget.month.month, 1);
      final days = DateTime(widget.month.year, widget.month.month + 1, 0).day;
      final offset = (start.weekday + 6) % 7;
      final count = offset + days;
      final rows = (count / 7).ceil();
      final scheme = Theme.of(context).colorScheme;
      return LedgerCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const ApIcon(ApIconName.calendar, size: 20),
                const SizedBox(width: ApSpace.sm),
                Expanded(
                  child: Text(
                    trKey('featuresReportsHeatmapExpenseTitle'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  '${widget.month.year}-${widget.month.month.toString().padLeft(2, '0')}',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
            const SizedBox(height: ApSpace.md),
            Row(
              children: [
                for (var weekday = 0; weekday < 7; weekday++)
                  Expanded(
                    child: Center(
                      child: Text(
                        DateFormat.E(appIntlLocaleTag)
                            .format(DateTime.utc(2024, 1, 1 + weekday)),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: ApSpace.xs),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: ApSpace.xs,
                crossAxisSpacing: ApSpace.xs,
              ),
              itemCount: rows * 7,
              itemBuilder: (context, index) {
                final day = index - offset + 1;
                if (day < 1 || day > days) return const SizedBox.shrink();
                final date = DateTime(
                  widget.month.year,
                  widget.month.month,
                  day,
                );
                final key = _date(date);
                final amount = daily[key] ?? 0;
                final level = amount <= 0 || max <= 0
                    ? 0
                    : (amount / max * 4).ceil().clamp(1, 4);
                final alpha = level == 0 ? .06 : .12 + level * .14;
                return Semantics(
                  button: true,
                  label: trKey('featuresReportsHeatmapCellLabel', {
                    'date': key,
                    'amount': twd(amount),
                  }),
                  child: Material(
                    color: scheme.error.withValues(alpha: alpha),
                    borderRadius: ApRadius.rSm,
                    child: InkWell(
                      key: ValueKey('dashboard-heatmap-date-$key'),
                      borderRadius: ApRadius.rSm,
                      onTap: () => _onDateTap(key),
                      child: Center(
                        child: Text(
                          '$day',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (_previewedDate != null)
              Padding(
                padding: const EdgeInsets.only(top: ApSpace.xs),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    trKey('featuresReportsHeatmapCellLabel', {
                      'date': _previewedDate!,
                      'amount': twd(daily[_previewedDate] ?? 0),
                    }),
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ),
            if (snapshot.hasError)
              Padding(
                padding: const EdgeInsets.only(top: ApSpace.sm),
                child: Text(trKey('featuresReportsHeatmapLoadFailed')),
              ),
          ],
        ),
      );
    },
  );
}

class _AssetBalances extends StatelessWidget {
  final Dashboard d;
  const _AssetBalances({required this.d});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _DashboardStats(
      spacing: ApSpace.md,
      children: [
        _StatCard(
          label: trKey('mobileLegacyBankBalance'),
          value: twd(d.bankBalance),
          color: scheme.onSurface,
          background: scheme.surface,
          icon: ApIconName.bank,
        ),
        _StatCard(
          label: trKey('mobileLegacyStockMarketValue'),
          value: d.stockCurrenciesMixed
              ? '—'
              : d.stockCurrency == 'TWD'
              ? twd(d.stockMarketValue)
              : money(d.stockMarketValue, d.stockCurrency),
          color: scheme.onSurface,
          background: scheme.surface,
          icon: ApIconName.stocks,
        ),
      ],
    );
  }
}

/// Keep amounts legible on narrow phones and with larger system text.
class _DashboardStats extends StatelessWidget {
  const _DashboardStats({required this.children, required this.spacing});

  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final minColumnWidth =
            118 * MediaQuery.textScalerOf(context).scale(16) / 16;
        final width = constraints.maxWidth >= minColumnWidth * 2 + spacing
            ? (constraints.maxWidth - spacing) / 2
            : constraints.maxWidth;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.color,
    required this.background,
    required this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final Color background;
  final ApIconName icon;

  @override
  Widget build(BuildContext context) {
    return LedgerCard(
      color: background,
      padding: const EdgeInsets.all(ApSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ApIcon(icon, color: color, size: 20),
              const SizedBox(width: ApSpace.sm),
              Expanded(
                child: Text(label, style: TextStyle(color: color)),
              ),
            ],
          ),
          const SizedBox(height: ApSpace.xs),
          Text(value, style: apMoneyStyle(context, fontSize: 18, color: color)),
        ],
      ),
    );
  }
}

class _CashFlowSummary extends StatelessWidget {
  const _CashFlowSummary({required this.d, required this.onOpen});

  final Dashboard d;
  final ValueChanged<CashFlowType> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LedgerCard(
      padding: EdgeInsets.zero,
      borderRadius: ApRadius.rXl,
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF753249), Color(0xFF994261), Color(0xFF804052)],
        stops: [0, .56, 1],
      ),
      child: Stack(
        children: [
          const PositionedDirectional(
            top: ApSpace.xs,
            end: ApSpace.md,
            child: Opacity(
              opacity: .22,
              child: ApIcon(ApIconName.pilot, size: 96),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(ApSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const ApIcon(ApIconName.net, size: 20, color: Colors.white),
                    const SizedBox(width: ApSpace.sm),
                    Expanded(
                      child: Text(
                        trKey('uxPeriodBalance'),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: ApSpace.sm),
                Semantics(
                  label: trKey('uxPeriodBalance'),
                  value: twd(d.net),
                  excludeSemantics: true,
                  child: Text(
                    twd(d.net),
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: ApSpace.xs),
                Text(
                  trKey(
                    d.recent.isEmpty
                        ? 'uxPeriodEmpty'
                        : d.net > 0
                        ? 'uxPeriodSurplus'
                        : d.net < 0
                        ? 'uxPeriodDeficit'
                        : 'uxPeriodEven',
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: ApSpace.lg),
                _DashboardStats(
                  spacing: ApSpace.sm,
                  children: [
                    _MiniStat(
                      onTap: () => onOpen(CashFlowType.income),
                      icon: ApIconName.income,
                      label: trKey('dashboardOverviewIncome'),
                      value: twd(d.income),
                    ),
                    _MiniStat(
                      onTap: () => onOpen(CashFlowType.expense),
                      icon: ApIconName.expense,
                      label: trKey('dashboardOverviewExpense'),
                      value: twd(d.expense),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.onTap,
    required this.icon,
    required this.label,
    required this.value,
  });

  final VoidCallback onTap;
  final ApIconName icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: ApRadius.rMd,
        child: Container(
          padding: const EdgeInsets.all(ApSpace.md),
          decoration: BoxDecoration(
            color: const Color(0x26992E4B),
            borderRadius: ApRadius.rMd,
            border: Border.all(color: const Color(0x44FFFFFF)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ApIcon(icon, size: 18, color: Colors.white),
                  const SizedBox(width: ApSpace.xs),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: Colors.white),
                    ),
                  ),
                  const Icon(
                    Icons.arrow_outward,
                    size: 14,
                    color: Colors.white,
                  ),
                ],
              ),
              const SizedBox(height: ApSpace.xs),
              Text(value, style: apMoneyStyle(context, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 父分類彙總後的扇區（與 Web dashboard 的 groupCategoryRows 對應）。
class _CatGroup {
  final String id;
  final String name;
  final String color;
  num total;
  _CatGroup({required this.id, required this.name, required this.color})
    : total = 0;
}

class _CategoryPie extends StatelessWidget {
  final List<CatNode> nodes;
  final ValueChanged<String> onOpenCategory;
  const _CategoryPie({required this.nodes, required this.onOpenCategory});

  /// 與 Web 儀表板「支出分類」相同的邏輯：API 回傳的子分類節點依父分類彙總，
  /// 父分類金額為其子分類總和，再依金額由大到小排序。
  List<_CatGroup> _groupByParent() {
    final groups = <String, _CatGroup>{};
    for (final n in nodes) {
      final g = groups.putIfAbsent(
        n.parentId,
        () => _CatGroup(
          id: n.parentId.startsWith('parent-')
              ? (n.categoryId.isEmpty ? '__uncategorized__' : n.categoryId)
              : n.parentId,
          name: n.parentName,
          color: n.parentColor,
        ),
      );
      g.total += n.total;
    }
    return groups.values.toList()..sort((a, b) => b.total.compareTo(a.total));
  }

  /// 扇區百分比標籤畫在使用者自訂的分類色上，依亮度選黑或白確保對比。

  @override
  Widget build(BuildContext context) {
    if (nodes.isEmpty) return const SizedBox.shrink();
    final shown = _groupByParent();
    final total = shown.fold<num>(0, (s, n) => s + n.total);
    final summary = shown.map((n) => '${n.name} ${twd(n.total)}').join(', ');
    return LedgerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: trKey('dashboardSectionsExpenseCategories')),
          const SizedBox(height: ApSpace.lg),
          Semantics(
            container: true,
            label: summary,
            child: SizedBox(
              height: 180,
              child: PieChart(
                PieChartData(
                  sectionsSpace: 2,
                  centerSpaceRadius: 40,
                  sections: [
                    for (final n in shown)
                      PieChartSectionData(
                        value: n.total.toDouble(),
                        color: parseColor(n.color),
                        title: total > 0
                            ? '${(n.total / total * 100).round()}%'
                            : '',
                        radius: 50,
                        titleStyle: TextStyle(
                          fontSize: 11,
                          color: apChartLabelColor(parseColor(n.color)),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: ApSpace.md),
          Wrap(
            spacing: ApSpace.md,
            runSpacing: ApSpace.xs + 2,
            children: [
              for (final n in shown)
                TextButton.icon(
                  onPressed: () => onOpenCategory(n.id),
                  icon: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: parseColor(n.color),
                      shape: BoxShape.circle,
                    ),
                  ),
                  label: Text(
                    total > 0
                        ? '${n.name}　${twd(n.total)}　${(n.total / total * 100).toStringAsFixed(1)}%'
                        : '${n.name}　${twd(n.total)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecentTile extends StatelessWidget {
  final Txn t;
  final VoidCallback onTap;
  const _RecentTile({required this.t, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isIncome = t.type == 'income';
    final isTransfer = t.type == 'transfer';
    final color = isTransfer
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : flowColor(income: isIncome, context: context);
    final icon = isTransfer
        ? Icons.swap_horiz
        : (isIncome ? Icons.south_west : Icons.north_east);
    // Only the ListTile handles taps so assistive tech exposes one action.
    return LedgerCard(
      margin: const EdgeInsets.only(bottom: ApSpace.sm),
      padding: EdgeInsets.zero,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: ApSpace.md + 2,
          vertical: ApSpace.xs,
        ),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.14),
          child: Icon(icon, color: color, size: 18),
        ),
        title: Text(
          t.catName?.isNotEmpty == true
              ? t.catName!
              : (t.note.isEmpty ? trKey('dashboardUncategorized') : t.note),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(t.date),
        trailing: TransactionAmount(t, color: color),
      ),
    );
  }
}

class _RecentTransactions extends StatelessWidget {
  final List<Txn> transactions;
  final VoidCallback? onShowAll;
  final ValueChanged<Txn> onOpen;
  const _RecentTransactions({
    required this.transactions,
    required this.onShowAll,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: ApSpace.xs,
            bottom: ApSpace.sm,
          ),
          child: Semantics(
            header: true,
            child: Text(
              trKey('dashboardSectionsRecentTransactions'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        if (transactions.isEmpty)
          LedgerCard(
            child: Row(
              children: [
                const ApIcon(ApIconName.empty, size: 58),
                const SizedBox(width: ApSpace.md),
                Expanded(
                  child: Text(
                    trKey(
                      ApiClient.instance.activeLedgerReadOnly
                          ? 'ledgerReadOnlyNotice'
                          : 'uxEmptyLedgerHint',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ...transactions
            .take(10)
            .map(
              (transaction) =>
                  _RecentTile(t: transaction, onTap: () => onOpen(transaction)),
            ),
        if (onShowAll != null && transactions.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: onShowAll,
              child: Text(trKey('uxViewAllTransactions')),
            ),
          ),
      ],
    );
  }
}
