import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../api_client.dart';
import '../brand.dart';
import '../l10n.dart';
import '../theme.dart';
import '../widgets.dart';
import 'accounts_screen.dart';
import 'budgets_screen.dart';
import 'categories_screen.dart';
import 'changelog_screen.dart';
import 'ledger_screen.dart';
import 'onboarding_screen.dart';
import 'recurring_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';

class MoreScreen extends StatefulWidget {
  final VoidCallback onLoggedOut;
  final VoidCallback onLedgerChanged;
  final List<String> pinnedDestinationIds;
  final VoidCallback? onEditNavigation;
  final ValueChanged<String>? onNavigate;

  const MoreScreen({
    super.key,
    required this.onLoggedOut,
    required this.onLedgerChanged,
    this.pinnedDestinationIds = const [],
    this.onEditNavigation,
    this.onNavigate,
  });

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

typedef _Tool = ({String key, Widget icon, VoidCallback open});

class _MoreScreenState extends State<MoreScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _Tool destination(Widget icon, String key, Widget Function() page) => (
      icon: icon,
      key: key,
      open: () =>
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => page())),
    );

    final groups = <String, List<_Tool>>{
      'uxLedgerTools': [
        destination(
          const ApIcon(ApIconName.ledger),
          'ledgerSwitchTitle',
          () => LedgerScreen(onLedgerChanged: widget.onLedgerChanged),
        ),
        destination(
          const ApIcon(ApIconName.bank),
          'navAccounts',
          () => AccountsScreen(),
        ),
        destination(
          const ApIcon(ApIconName.category),
          'navCategories',
          () => CategoriesScreen(),
        ),
        destination(
          const ApIcon(ApIconName.recurring),
          'navRecurring',
          () => RecurringScreen(),
        ),
      ],
      'uxBudgetsAndReports': [
        destination(
          const ApIcon(ApIconName.budget),
          'mobileLegacyBudgets',
          () => BudgetsScreen(),
        ),
        destination(
          const ApIcon(ApIconName.report),
          'navReports',
          () => ReportsScreen(),
        ),
      ],
      'uxSettingsAndHelp': [
        destination(
          const ApIcon(ApIconName.settings),
          'settingsTitle',
          () => SettingsScreen(onLoggedOut: widget.onLoggedOut),
        ),
        (
          icon: const Icon(Icons.help_outline),
          key: 'mobileLegacyGettingStarted',
          open: () => OnboardingScreen.show(context),
        ),
        destination(
          const Icon(Icons.info_outline),
          'shellVersionInfo',
          () => ChangelogScreen(),
        ),
        if (kDebugMode)
          (
            icon: const Icon(Icons.bug_report_outlined),
            key: 'mobileLegacyTestSentryConfiguration',
            open: () {
              Sentry.metrics.count('verify_button_tapped', 1);
              Sentry.metrics.distribution(
                'verify_latency',
                187,
                unit: SentryMetricUnit.millisecond,
              );
              Sentry.logger.fmt.info('Test log from %s', ['Sentry']);
              throw StateError('This is test exception');
            },
          ),
      ],
    };
    final pinned = widget.pinnedDestinationIds.toSet();
    final primaryShortcuts = <_Tool>[
      if (!pinned.contains('home') && widget.onNavigate != null)
        (
          icon: const ApIcon(ApIconName.home),
          key: 'mobileLegacyHome',
          open: () => widget.onNavigate!('home'),
        ),
      if (!pinned.contains('transactions') && widget.onNavigate != null)
        (
          icon: const ApIcon(ApIconName.wallet),
          key: 'uxBookkeeping',
          open: () => widget.onNavigate!('transactions'),
        ),
      if (!pinned.contains('stocks') && widget.onNavigate != null)
        (
          icon: const ApIcon(ApIconName.stocks),
          key: 'featuresCommonStock',
          open: () => widget.onNavigate!('stocks'),
        ),
    ];
    if (primaryShortcuts.isNotEmpty) {
      groups['uxPrimaryDestinations'] = primaryShortcuts;
    }
    for (final entry in groups.entries.toList()) {
      groups[entry.key] = entry.value
          .where(
            (item) => switch (item.key) {
              'navAccounts' => !pinned.contains('accounts'),
              'mobileLegacyBudgets' => !pinned.contains('budget'),
              'navReports' => !pinned.contains('reports'),
              _ => true,
            },
          )
          .toList();
    }
    final term = _query.trim().toLowerCase();
    bool matches(String key) => trKey(key).toLowerCase().contains(term);
    final results = [
      for (final group in groups.entries)
        (
          key: group.key,
          items: group.value
              .where((item) => matches(group.key) || matches(item.key))
              .toList(),
        ),
    ];
    Widget tile(_Tool item) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: ApSpace.xs),
      horizontalTitleGap: ApSpace.sm,
      minTileHeight: 48,
      leading: item.icon,
      title: Text(trKey(item.key)),
      trailing: const Icon(Icons.chevron_right, size: 16),
      onTap: item.open,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(trKey('mobileLegacyMore')),
        actions: [
          if (widget.onEditNavigation != null)
            IconButton(
              tooltip: trKey('uxEditPrimaryNavigation'),
              onPressed: widget.onEditNavigation,
              icon: const Icon(Icons.tune),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(ApSpace.lg),
        children: [
          if (ApiClient.instance.activeLedgerReadOnly)
            Padding(
              padding: const EdgeInsets.only(bottom: ApSpace.md),
              child: Text(trKey('ledgerReadOnlyNotice')),
            ),
          TextField(
            controller: _search,
            onChanged: (value) => setState(() => _query = value),
            decoration: InputDecoration(
              labelText: trKey('uxFindTool'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: trKey('commonClear'),
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
          ),
          const SizedBox(height: ApSpace.md),
          if (results.every((group) => group.items.isEmpty))
            Semantics(liveRegion: true, child: Text(trKey('uxNoToolMatches'))),
          for (final group in results)
            if (group.items.isNotEmpty) ...[
              LedgerCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        trKey(group.key),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    const SizedBox(height: ApSpace.xs),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final twoColumns =
                            constraints.maxWidth >= 280 &&
                            MediaQuery.textScalerOf(context).scale(16) <= 20;
                        final tileWidth = twoColumns
                            ? (constraints.maxWidth - ApSpace.sm) / 2
                            : constraints.maxWidth;
                        return Wrap(
                          spacing: ApSpace.sm,
                          children: [
                            for (final item in group.items)
                              SizedBox(width: tileWidth, child: tile(item)),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: ApSpace.md),
            ],
        ],
      ),
    );
  }
}
