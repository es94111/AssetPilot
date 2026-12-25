import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import 'home_actions.dart';
import 'home_cards.dart';
import 'home_controller.dart';
import 'home_data.dart';

/// 總資產：現在多少、比上月底多少、近一年走勢、組成。
class HomeWorthCard extends StatelessWidget {
  const HomeWorthCard({
    super.key,
    required this.worth,
    required this.history,
    required this.hidden,
    required this.onRetry,
    required this.actions,
  });

  final HomeWorth worth;
  final HomeSection<List<HomeWorthPoint>> history;
  final bool hidden;
  final VoidCallback onRetry;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final points = history.data ?? const [];
    // 上個月底是倒數第二點。缺股價或匯率時算出來的差額不準，就不寫。
    final before = points.length > 1 ? points[points.length - 2] : null;
    final change =
        before != null &&
            before.complete &&
            worth.complete &&
            (before.total != 0 || worth.total != 0)
        ? worth.total - before.total
        : null;
    // 現在算得完整時，過去缺資料的月份空著；連現在都缺，就照樣畫並在上面註明。
    final gaps = worth.complete && points.any((point) => !point.complete);
    final note = worthNote(worth);
    return ApCard(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            padding: homeHeaderPadding,
            title: trKey('uiAppHomeNetWorth'),
            link: trKey('uiAppHomeAccounts'),
            onLink: actions.openAccounts,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ApMoney.hero(worth.total, style: ApType.amountMid),
                if (change != null)
                  Wrap(
                    spacing: 6,
                    children: [
                      Text(
                        trKey('uiAppHomeVsMonthEnd'),
                        style: ApType.body.copyWith(color: p.text2),
                      ),
                      ApMoney(
                        change,
                        sign: ApSign.always,
                        style: ApType.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                if (note != null)
                  Text(note, style: ApType.sub.copyWith(color: p.warn)),
              ],
            ),
          ),
          if (points.isEmpty && !history.loading) ...[
            if (history.failed) HomeSectionFailed(onRetry: onRetry),
          ] else if (points.isNotEmpty && points.every((v) => v.total == 0))
            HomeEmptyLine(trKey('uiAppHomeWorthEmpty'))
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: ApLine(
                dates: [for (final point in points) point.date],
                series: [
                  ApLineSeries(
                    name: trKey('uiAppHomeNetWorth'),
                    values: [
                      for (final point in points)
                        gaps && !point.complete ? null : point.total,
                    ],
                  ),
                ],
                monthly: true,
                heading: trKey('uiAppHomeWorthYear'),
                height: 140,
                hidden: hidden,
                state: points.isEmpty
                    ? const ApChartState.loading()
                    : const ApChartState.ready(),
              ),
            ),
          if (gaps)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                trKey('uiAppHomeWorthMissing'),
                style: ApType.sub.copyWith(color: p.text2),
              ),
            ),
          _Part(label: trKey('uiAppHomeCash'), value: worth.cash),
          _Part(label: trKey('uiAppHomeStocks'), value: worth.stocks),
          if (worth.debt != 0)
            _Part(
              label: trKey('uiAppHomeDebt'),
              value: worth.debt,
              action: trKey('uiAppAccRepayShort'),
              onTap: actions.openRepay,
            ),
        ],
      ),
    );
  }
}

class _Part extends StatelessWidget {
  const _Part({
    required this.label,
    required this.value,
    this.action,
    this.onTap,
  });

  final String label;
  final num value;

  /// 按下去要做的事，寫在名稱旁邊。[onTap] 是 null 時不寫。
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final row = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(label, style: ApType.body.copyWith(color: p.text2)),
            ),
            if (onTap != null && action != null) ...[
              const SizedBox(width: 10),
              Text(
                action!,
                style: ApType.body.copyWith(
                  color: p.accentText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Icon(ApIcons.chevronRight, size: 16, color: p.accentText),
            ],
          ],
        ),
        ApMoney(
          value,
          style: ApType.body.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
    if (onTap == null) {
      return MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
          child: row,
        ),
      );
    }
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: ApLayout.touch),
            alignment: AlignmentDirectional.centerStart,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(width: double.infinity, child: row),
          ),
        ),
      ),
    );
  }
}

/// 投資：總市值與帳面損益。預設沒打開，打開了才讀資料。
class HomeInvestCard extends StatelessWidget {
  const HomeInvestCard({
    super.key,
    required this.section,
    required this.onRetry,
    required this.actions,
  });

  final HomeSection<PortfolioSummary> section;
  final VoidCallback onRetry;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final data = section.data;
    return ApCard(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            padding: homeHeaderPadding,
            title: trKey('uiAppInvest'),
            link: trKey('uiAppHomeHoldings'),
            onLink: actions.openStocks,
          ),
          if (data == null)
            section.failed
                ? HomeSectionFailed(onRetry: onRetry)
                : const _LoadingLines()
          else if (data.totalMarketValue == 0 && data.totalCost == 0)
            HomeEmptyLine(trKey('uiAppHomeInvestEmpty'))
          else ...[
            _Part(
              label: trKey('uiAppHomeMarketValue'),
              value: data.totalMarketValue,
            ),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 5, 16, 5),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(
                      trKey('uiAppHomeBookProfit'),
                      style: ApType.body.copyWith(color: context.ap.text2),
                    ),
                    ApChange(
                      amount: data.totalPL,
                      percent: data.totalReturnRate,
                      style: ApType.body,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 目標：最多三個，還差多少。按「全部」到規劃的目標頁。
class HomeGoalsCard extends StatelessWidget {
  const HomeGoalsCard({
    super.key,
    required this.readOnly,
    required this.section,
    required this.onRetry,
    required this.actions,
  });

  /// 檢視者不能新增。
  final bool readOnly;
  final HomeSection<List<HomeGoal>> section;
  final VoidCallback onRetry;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final data = section.data;
    return ApCard(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            padding: homeHeaderPadding,
            title: trKey('uiAppHomeGoals'),
            link: trKey('uiAppHomeAll'),
            onLink: actions.openGoals,
          ),
          if (data == null)
            section.failed
                ? HomeSectionFailed(onRetry: onRetry)
                : const _LoadingLines()
          else if (data.isEmpty)
            HomeEmptyLine(
              trKey('uiAppHomeGoalsEmpty'),
              action: readOnly ? null : trKey('featuresGoalsNewGoal'),
              onAction: actions.openGoals,
            )
          else
            for (final goal in data.take(3)) _Goal(goal),
        ],
      ),
    );
  }
}

class _Goal extends StatelessWidget {
  const _Goal(this.goal);

  final HomeGoal goal;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final date = goal.targetDate;
    final small = ApType.sub.copyWith(color: p.text2);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(goal.name, style: ApType.row),
                Text(
                  '${goal.percent.floor()}%',
                  style: ApType.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(ApCorner.pill),
                child: LinearProgressIndicator(
                  value: (goal.percent / 100).clamp(0, 1).toDouble(),
                  minHeight: 10,
                  color: p.text,
                  backgroundColor: p.surface2,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ApMoney(goal.saved, style: small),
                    Text(' / ', style: small),
                    ApMoney(goal.target, style: small),
                  ],
                ),
                Text(
                  [
                    if (goal.achieved)
                      trKey('uiAppHomeGoalDone')
                    else ...[
                      if (goal.behind) trKey('uiAppHomeGoalBehind'),
                      if (date != null)
                        trKey('uiAppHomeGoalBy', {
                          'date': '${date.year}/${date.month}/${date.day}',
                        }),
                    ],
                  ].join(' · '),
                  style: small,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadingLines extends StatelessWidget {
  const _LoadingLines();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
    child: ApSkeleton(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ApBone(width: 180, height: 18),
          SizedBox(height: 10),
          ApBone(width: 120),
        ],
      ),
    ),
  );
}
