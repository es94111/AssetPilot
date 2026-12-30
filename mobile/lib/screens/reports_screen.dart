import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/insight_api.dart';
import '../api_client.dart';
import '../l10n.dart';
import '../ui/ui.dart';
import 'info_board/info_board_screen.dart';
import 'ledger_title.dart';
import 'plan/plan_widgets.dart';
import 'report_schedule_screen.dart';
import 'reports/export_file.dart';
import 'reports/no_rate_card.dart';
import 'reports/report_categories.dart';
import 'reports/report_currency.dart';
import 'reports/report_heatmap_screen.dart';
import 'reports/report_hero.dart';
import 'reports/report_model.dart';
import 'reports/report_moves.dart';
import 'reports/report_source.dart';
import 'reports/report_toolbar.dart';
import 'reports/report_trend.dart';
import 'transaction_form_screen.dart';

/// 報表：一句話的答案、每天花多少、花在哪裡、和上一段比差在哪裡。
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, this.initialRange});

  /// 從首頁點進來時，看首頁的那個月。
  final DateTimeRange? initialRange;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late final _source = ReportSource(switch (widget.initialRange) {
    final range? => ReportRange(isoDay(range.start), isoDay(range.end)),
    null => null,
  });

  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _source.start();
  }

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _source,
      ApiClient.instance.activeLedgerReadOnlyChanges,
    ]),
    builder: (context, _) => ApScaffold(
      titleWidget: LedgerPageTitle(trKey('uiAppReports')),
      actions: [
        ApIconButton(
          icon: ApIcons.download,
          label: trKey('featuresReportsExportCsv'),
          onPressed: _exporting ? null : _export,
        ),
        ReportOptionsButton(
          currency: _source.currency,
          available: _source.currencies,
          rate: _source.stale ? null : _source.data?.data.rate,
          onCurrency: (currency) => _source.show(currency: currency),
        ),
        const ApHideAmountsButton(),
      ],
      body: LayoutBuilder(builder: _body),
    ),
  );

  /// 匯出目前選的這一段，和畫面上的條件相同。
  Future<void> _export() async {
    final query = _source.query;
    setState(() => _exporting = true);
    await exportFile(
      context,
      types: const ['csv'],
      download: () => ApiClient.instance.exportReport(
        type: query.kind.name,
        from: query.range.from,
        to: query.range.to,
        currency: query.currency,
      ),
    );
    if (mounted) setState(() => _exporting = false);
  }

  void _open(Widget page) => unawaited(
    Navigator.of(context).push<void>(ApPageRoute(builder: (_) => page)),
  );

  Widget _body(BuildContext context, BoxConstraints box) {
    final wide =
        box.maxWidth >= planTwoColumns &&
        MediaQuery.textScalerOf(context).scale(16) < 22;
    final width = wide ? ApLayout.content : ApLayout.form;
    final side = ((box.maxWidth - width) / 2).clamp(0.0, double.infinity);
    final view = _source.failed ? null : _source.data;
    final children = [
      ReportToolbar(source: _source, wide: wide),
      if (_source.failed && rateMissing(_source.error))
        NoRateCard(
          currency: _source.currency,
          onTwd: () => _source.show(currency: reportCurrency),
        )
      else if (_source.failed)
        PlanFailed(error: _source.error, onRetry: _source.load)
      else if (view == null)
        const _Loading()
      else ...[
        if (_source.error != null)
          PlanStale(
            error: _source.error,
            at: _source.savedAt,
            onRetry: _source.loading ? null : _source.load,
          ),
        // 換條件時舊的內容變淡留著，讀好再換掉。
        AnimatedOpacity(
          opacity: _source.stale ? .5 : 1,
          duration: apTime(context, ApTime.toggle),
          child: IgnorePointer(
            ignoring: _source.stale,
            child: _content(view, wide),
          ),
        ),
      ],
      _more(),
    ];
    return ApRefresh(
      onRefresh: _source.load,
      child: ListView.separated(
        key: const PageStorageKey('reports'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          side + 16,
          8,
          side + 16,
          ApScaffold.bottomPadding(context),
        ),
        itemCount: children.length,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (_, index) => children[index],
      ),
    );
  }

  Widget _content(ReportView view, bool wide) {
    final data = view.data;
    final trend = ReportTrend(
      view: view,
      monthly: _source.monthly,
      onMonthly: (value) => _source.monthly = value,
      onLonger: _longer,
    );
    final moves = reportMoves(view).isEmpty ? null : ReportMoves(view);
    final categories = data.categories.isEmpty
        ? null
        // 換成收入時，展開的分類重新收起來。
        : ReportCategories(view, key: ValueKey(view.kind));
    final parts = data.isEmpty
        // 去年同期或上個月有紀錄時，差多少仍然有用。
        ? [_nothing(view), ?moves]
        : [if (data.daily.isNotEmpty) trend, ?categories, ?moves];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReportHero(view, wide: wide),
        if (ReportRateNote.shows(data.rate))
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: ReportRateNote(data.rate),
          ),
        const SizedBox(height: 16),
        if (wide && !data.isEmpty && categories != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: PlanColumn([if (data.daily.isNotEmpty) trend, ?moves]),
              ),
              const SizedBox(width: 16),
              Expanded(child: categories),
            ],
          )
        else
          PlanColumn(parts),
      ],
    );
  }

  void _longer() => _source.show(period: ReportPeriod.last6);

  /// 這段期間什麼都沒有：不畫空的圖，直接給下一步。
  Widget _nothing(ReportView view) {
    final canAdd =
        !ApiClient.instance.activeLedgerReadOnly &&
        view.range.to.compareTo(view.today) >= 0;
    return ApCard(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        children: [
          ApEmptyState(
            title: trKey(
              view.kind == ReportKind.expense
                  ? 'uiReportsNoneExpense'
                  : 'uiReportsNoneIncome',
            ),
            message: trKey(
              canAdd ? 'uiReportsNoneHint' : 'uiAppReportsNoneRead',
            ),
            actionLabel: canAdd ? trKey('uiHomeWelcomeAdd') : null,
            onAction: () => unawaited(
              Navigator.of(context, rootNavigator: true).push<bool>(
                ApPageRoute(
                  fullscreenDialog: true,
                  builder: (_) =>
                      TransactionFormScreen(initialType: view.kind.name),
                ),
              ),
            ),
          ),
          if (view.query.period != ReportPeriod.last6)
            ApButton.outline(
              label: trKey('uiReportsSeeLonger'),
              onPressed: _longer,
            ),
        ],
      ),
    );
  }

  /// 不常用的：定期寄送、熱力圖、年度月表。
  Widget _more() => ApCard.rows(
    rows: [
      ApRow(
        leading: Icon(ApIcons.mail, size: 22, color: context.ap.text2),
        title: trKey('uiReportsSchedule'),
        subtitle: trKey('uiAppReportsScheduleHint'),
        chevron: true,
        onTap: () => unawaited(
          Navigator.of(context).push<void>(
            ApPageRoute(builder: (_) => const ReportScheduleScreen()),
          ),
        ),
      ),
      ApRow(
        leading: Icon(ApIcons.grid3x3, size: 22, color: context.ap.text2),
        title: trKey('uiAppReportsHeatmap'),
        subtitle: trKey('uiAppReportsHeatmapHint'),
        chevron: true,
        onTap: () => _open(ReportHeatmapScreen(currency: _source.currency)),
      ),
      ApRow(
        leading: Icon(ApIcons.table2, size: 22, color: context.ap.text2),
        title: trKey('uiAppReportsBoard'),
        subtitle: trKey('uiAppReportsBoardHint'),
        chevron: true,
        onTap: () => _open(const InfoBoardScreen()),
      ),
    ],
  );
}

/// 第一次讀取的骨架，位置和讀好之後一樣。
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => ApSkeleton(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ApBone(width: 90),
        const SizedBox(height: 14),
        const ApBone(width: 210, height: 40, radius: 10),
        const SizedBox(height: 14),
        const ApBone(width: 260),
        const SizedBox(height: 28),
        for (var i = 0; i < 2; i++) ...[
          const ApCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ApBone(width: 110, height: 18),
                SizedBox(height: 18),
                ApBone(height: 170, radius: 12),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    ),
  );
}
