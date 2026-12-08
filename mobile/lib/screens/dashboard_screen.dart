import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../api_client.dart';
import '../app_widget_sync.dart';
import '../brand.dart';
import '../format.dart';
import '../models.dart';
import '../platform/widget_snapshot_service.dart';
import '../widgets.dart';
import '../l10n.dart';
import '../theme.dart';
import 'transaction_form_screen.dart';
import 'transactions_screen.dart';
import 'reports_screen.dart';

class DashboardScreen extends StatefulWidget {
  final VoidCallback? onShowTransactions;
  final VoidCallback? onTransactionsChanged;
  final int transactionsRevision;

  const DashboardScreen({
    super.key,
    this.onShowTransactions,
    this.onTransactionsChanged,
    this.transactionsRevision = 0,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late DateTime _month;
  late Future<Dashboard> _future;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _future = _load(_yearMonth(_month));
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
      _future = _load(_ym);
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
                _CashFlowSummary(d: d, onOpen: _openCashFlow),
                const SizedBox(height: ApSpace.md),
                _AssetBalances(d: d),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: _openReports,
                    icon: const ApIcon(ApIconName.report, size: 20),
                    label: Text(trKey('uxViewReports')),
                  ),
                ),
                const SizedBox(height: ApSpace.md),
                Semantics(
                  header: true,
                  child: Text(
                    trKey('dashboardSectionsRecentTransactions'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: ApSpace.sm),
                if (d.recent.isEmpty)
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
                  )
                else ...[
                  ...d.recent
                      .take(10)
                      .map((transaction) => _RecentTile(t: transaction)),
                  if (widget.onShowTransactions != null)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        onPressed: widget.onShowTransactions,
                        child: Text(trKey('uxViewAllTransactions')),
                      ),
                    ),
                ],
                const SizedBox(height: ApSpace.lg),
                OptionGroup(
                  label: trKey('uxDashboardDetails'),
                  children: [_CategoryPie(nodes: d.catBreakdown)],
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
  final String name;
  final String color;
  num total;
  _CatGroup({required this.name, required this.color}) : total = 0;
}

class _CategoryPie extends StatelessWidget {
  final List<CatNode> nodes;
  const _CategoryPie({required this.nodes});

  /// 與 Web 儀表板「支出分類」相同的邏輯：API 回傳的子分類節點依父分類彙總，
  /// 父分類金額為其子分類總和，再依金額由大到小排序。
  List<_CatGroup> _groupByParent() {
    final groups = <String, _CatGroup>{};
    for (final n in nodes) {
      final g = groups.putIfAbsent(
        n.parentId,
        () => _CatGroup(name: n.parentName, color: n.parentColor),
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
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: parseColor(n.color),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: ApSpace.xs),
                    Text(
                      // 父分類佔總支出百分比，保留小數點第一位。
                      total > 0
                          ? '${n.name}　${twd(n.total)}　${(n.total / total * 100).toStringAsFixed(1)}%'
                          : '${n.name}　${twd(n.total)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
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
  const _RecentTile({required this.t});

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
    return LedgerCard(
      margin: const EdgeInsets.only(bottom: ApSpace.sm),
      padding: EdgeInsets.zero,
      child: ListTile(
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
