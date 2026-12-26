import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import 'dividend_year.dart';
import 'invest_actions.dart';
import 'invest_models.dart';
import 'invest_store.dart';
import 'invest_text.dart';
import 'record_rows.dart';
import 'section_slivers.dart';
import 'trade_filter.dart' show matchesStock;
import 'trades_tab.dart';

/// 股利：今年已領與預計、12 個月長條、待確認的與每一筆。
class DividendsTab extends StatefulWidget {
  const DividendsTab({super.key, required this.store, required this.query});

  final InvestStore store;
  final String query;

  @override
  State<DividendsTab> createState() => _DividendsTabState();
}

class _DividendsTabState extends State<DividendsTab> {
  /// null 是今年，跨年時跟著換。
  int? _picked;

  InvestStore get _store => widget.store;
  int get _year => _picked ?? _store.today.year;

  @override
  void initState() {
    super.initState();
    // 預估要知道當時有幾股。
    _store.need([_store.dividends, _store.trades]);
  }

  Future<void> _sync() async {
    final outcome = await _store.syncDividends();
    if (!mounted || outcome == null) return;
    apToast(
      context,
      outcome.message,
      kind: outcome.wrong ? ApToastKind.error : ApToastKind.success,
    );
  }

  @override
  Widget build(BuildContext context) => InvestTabView(
    key: const ValueKey('invest-dividends'),
    store: _store,
    sections: [_store.dividends, _store.trades, _store.portfolio],
    slivers: _content,
  );

  List<Widget> _content(BuildContext context) {
    final all = _store.dividends.data!;
    final readOnly = _store.readOnly;
    if (all.isEmpty) {
      // 沒有股票就沒有東西可以記，先請他加入。
      final none = !readOnly && _store.portfolio.data!.stocks.isEmpty;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ApEmptyState(
                title: investText('NoDividends'),
                message: none
                    ? trKey('uiInvestDivEmptyNoStock')
                    : investText(
                        readOnly ? 'NoDividendsReadOnly' : 'NoDividendsHint',
                      ),
                actionLabel: readOnly
                    ? null
                    : investText(none ? 'AddStock' : 'RecordDividend'),
                onAction: () => none
                    ? addStock(context, _store)
                    : recordDividend(context, _store),
              ),
              if (!readOnly && !none) _syncButton(),
            ],
          ),
        ),
      ];
    }
    final searching = widget.query.trim().isNotEmpty;
    final rows = [
      for (final d in all)
        if (searching
            ? matchesStock(widget.query, d.name, d.symbol)
            : d.day.year == _year)
          d,
    ];
    return [
      if (!searching) SliverToBoxAdapter(child: _summary(context, all)),
      if (!readOnly && _store.dividendReviews.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          sliver: SliverToBoxAdapter(child: _reviews()),
        ),
      if (rows.isEmpty)
        SliverPadding(
          padding: const EdgeInsets.all(24),
          sliver: SliverToBoxAdapter(
            child: Text(
              investText(searching ? 'NoMatch' : 'NoDividendYear', {
                'year': _year,
              }),
              textAlign: TextAlign.center,
              style: ApType.body.copyWith(color: context.ap.text2),
            ),
          ),
        ),
      for (final (month, list) in groupByMonth(rows, (d) => d.day)) ...[
        SliverToBoxAdapter(
          child: SectionHeading(
            monthText(month, _store.today),
            trailing: [CountText(list.length)],
          ),
        ),
        CardListSliver(
          count: list.length,
          row: (index) => DividendRow(
            key: ValueKey(list[index].id),
            dividend: list[index],
            today: _store.today,
            onTap: () => openDividend(context, _store, list[index]),
          ),
        ),
      ],
      if (!readOnly && !searching)
        SliverPadding(
          padding: const EdgeInsets.only(top: 16),
          sliver: SliverToBoxAdapter(child: Center(child: _syncButton())),
        ),
    ];
  }

  Widget _syncButton() => Column(
    children: [
      ApButton.outline(
        label: investText(_store.syncing ? 'Syncing' : 'SyncDividends'),
        icon: ApIcons.refreshCw,
        busy: _store.syncing,
        onPressed: _sync,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
        child: Text(
          investText(_store.syncing ? 'SyncingHint' : 'SyncHint'),
          textAlign: TextAlign.center,
          style: ApType.sub.copyWith(color: context.ap.text3),
        ),
      ),
    ],
  );

  /// 自動同步時跳過、需要自己看一下的。
  Widget _reviews() => ApCard.rows(
    dividerInset: 16,
    rows: [
      ApRow(
        title: investText('ReviewCount', {
          'count': _store.dividendReviews.length,
        }),
        subtitle: investText('ReviewHint'),
        chevron: true,
        onTap: () => unawaited(
          apShowSheet<void>(
            context,
            title: investText('ReviewTitle'),
            builder: (context) => Column(
              children: [
                for (final text in _store.dividendReviews)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 4,
                    ),
                    child: InvestNote(text, warn: true),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    ],
  );

  final _years = DividendYearOnce();

  Widget _summary(BuildContext context, List<StockDividend> all) {
    final p = context.ap;
    final today = _store.today;
    final year = _years.of(
      year: _year,
      today: today,
      dividends: all,
      portfolio: _store.portfolio.data!,
      trades: _store.trades.data!,
    );
    final coming = year.totalWaiting + year.totalEstimated;
    final first = all.fold(
      today.year,
      (first, d) => d.day.year < first ? d.day.year : first,
    );
    final last = all.fold(
      today.year,
      (last, d) => d.day.year > last ? d.day.year : last,
    );
    final quiet = ApType.body.copyWith(color: p.text2);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          YearStepper(
            year: _year,
            first: first,
            last: last,
            onChanged: (year) =>
                setState(() => _picked = year == today.year ? null : year),
          ),
          Text(
            investText('ReceivedIn', {'year': _year}),
            style: quiet.copyWith(fontWeight: FontWeight.w500),
          ),
          ApMoney.hero(
            year.totalReceived,
            style: ApType.amountLarge.copyWith(fontSize: 40, height: 46 / 40),
          ),
          if (coming > 0)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(investText('StillComing'), style: quiet),
                ApMoney(
                  coming,
                  style: ApType.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          if (year.missingRates.isNotEmpty)
            InvestNote(
              investText('DividendNoRate', {
                'currency': year.missingRates.join('、'),
              }),
              warn: true,
            ),
          const SizedBox(height: 12),
          ApCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            child: ApBars(
              heading: investText('ByMonth'),
              labels: [
                for (var m = 1; m <= 12; m++) investText('Month', {'month': m}),
              ],
              titles: [
                for (var m = 1; m <= 12; m++)
                  investText('YearMonth', {'year': _year, 'month': m}),
              ],
              stacked: true,
              hidden: amountsHidden.value,
              highlight: _year == today.year ? today.month - 1 : null,
              height: 180,
              emptyText: investText('NoDividendYear', {'year': _year}),
              series: [
                ApBarSeries(
                  name: investText('Received'),
                  values: year.received,
                  color: p.income,
                ),
                // 不會發生的狀態不放進圖例。
                if (year.totalWaiting > 0)
                  ApBarSeries(
                    name: investText('Waiting'),
                    values: year.waiting,
                    color: Color.lerp(p.income, p.surface, .55),
                  ),
                if (year.totalEstimated > 0)
                  ApBarSeries(
                    name: investText('Estimated'),
                    values: year.estimated,
                    color: p.text2,
                    hatched: true,
                  ),
              ],
            ),
          ),
          if (year.totalEstimated > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: InvestNote(investText('EstimatedHint')),
            ),
        ],
      ),
    );
  }
}

/// `‹ 2026 年 ›`。
class YearStepper extends StatelessWidget {
  const YearStepper({
    super.key,
    required this.year,
    required this.first,
    required this.last,
    required this.onChanged,
  });

  final int year, first, last;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    if (first == last) return const SizedBox(height: 8);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ApIconButton(
          icon: ApIcons.chevronLeft,
          label: investText('EarlierYear'),
          onPressed: year > first ? () => onChanged(year - 1) : null,
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            trKey('uiAppStockYear', {'year': year}),
            style: ApType.section,
          ),
        ),
        ApIconButton(
          icon: ApIcons.chevronRight,
          label: investText('LaterYear'),
          onPressed: year < last ? () => onChanged(year + 1) : null,
        ),
      ],
    );
  }
}
