import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import 'home_actions.dart';
import 'home_cards.dart';
import 'home_controller.dart';
import 'home_data.dart';

/// 總資產：現在多少、比上月底多少、近一年走勢、組成。和選的月份無關。
class HomeWorthCard extends StatelessWidget {
  const HomeWorthCard({
    super.key,
    required this.worth,
    required this.history,
    required this.hidden,
    required this.readOnly,
    required this.onRetry,
    required this.actions,
  });

  final HomeWorth worth;
  final HomeSection<List<HomeWorthPoint>> history;
  final bool hidden, readOnly;
  final VoidCallback onRetry;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) => ApCard(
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
        if (worth.none)
          HomeEmptyLine(
            trKey('uiHomeNetWorthEmpty'),
            action: readOnly ? null : trKey('uiHomeNetWorthAdd'),
            onAction: actions.addAccount,
          )
        else ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ApMoney.hero(worth.total, style: ApType.amountMid),
          ),
          ..._trend(context),
          _Part(label: trKey('uiAppHomeCash'), value: worth.cash),
          _Part(label: trKey('uiAppHomeStocks'), value: worth.stocks),
          _Part(
            label: trKey('uiAppHomeDebt'),
            value: worth.debt,
            action: trKey('uiAppAccRepayShort'),
            onTap: worth.debt < 0 ? actions.openRepay : null,
          ),
          HomeWorthMissing(worth: worth, actions: actions),
        ],
      ],
    ),
  );

  List<Widget> _trend(BuildContext context) {
    final p = context.ap;
    final quiet = ApType.sub.copyWith(color: p.text2);
    if (history.data == null && history.failed) {
      return [
        HomeSectionFailed(
          text: trKey('uiHomeNetWorthTrendFailed'),
          onRetry: onRetry,
        ),
      ];
    }
    final points = homeWorthTrend(history.data ?? const []);
    if (history.data != null && points.length < 2) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(trKey('uiHomeNetWorthFirstMonth'), style: quiet),
        ),
      ];
    }
    // 缺股價的月份會突然少一截。今天是完整的，就只和完整的月份比。
    bool usable(HomeWorthPoint point) =>
        point.complete || !points.last.complete;
    final before = points.isEmpty ? null : points[points.length - 2];
    final change = before == null || !usable(before)
        ? null
        : worth.total - before.total;
    return [
      if (change != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            children: [
              Text(
                '${trKey('uiAppHomeVsMonthEnd')} ',
                style: ApType.body.copyWith(color: p.text2),
              ),
              ApMoney(
                change,
                sign: ApSign.always,
                style: ApType.body.copyWith(fontWeight: FontWeight.w600),
              ),
              if (before!.total > 0)
                Text(
                  '（${_percent(change / before.total * 100)}）',
                  style: ApType.body.copyWith(color: p.text2),
                ),
            ],
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: ApLine(
          dates: [for (final point in points) point.date],
          series: [
            ApLineSeries(
              name: trKey('uiAppHomeNetWorth'),
              values: [
                for (final point in points) usable(point) ? point.total : null,
              ],
            ),
          ],
          monthly: true,
          heading: trKey('uiAppHomeWorthYear'),
          height: 140,
          hidden: hidden,
          state: history.data == null
              ? const ApChartState.loading()
              : const ApChartState.ready(),
        ),
      ),
      if (!points.every(usable))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(trKey('uiAppHomeWorthMissing'), style: quiet),
        ),
    ];
  }

  static String _percent(num value) {
    final sign = value > 0
        ? '+'
        : value < 0
        ? '−'
        : '';
    return '$sign${formatPercent(value.abs())}';
  }
}

/// 開始記帳以前都是 0，不畫。
List<HomeWorthPoint> homeWorthTrend(List<HomeWorthPoint> points) =>
    points.skipWhile((point) => point.total == 0).toList();

/// 哪些沒有算進總資產，直接寫出來，按了去補。都有算到就不占位置。
class HomeWorthMissing extends StatelessWidget {
  const HomeWorthMissing({
    super.key,
    required this.worth,
    required this.actions,
  });

  final HomeWorth worth;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (worth.unpriced > 0)
        _link(
          context,
          trKey('uiHomeNetWorthUnpriced', {'count': worth.unpriced}),
          actions.openStocks,
        ),
      if (worth.missingRates.isNotEmpty)
        _link(
          context,
          trKey('uiHomeNetWorthNoRate', {
            'currencies': worth.missingRates.join('、'),
          }),
          actions.openAccounts,
        ),
    ],
  );

  Widget _link(BuildContext context, String text, VoidCallback onTap) {
    final color = context.ap.warn;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: ApLayout.touch),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: AlignmentDirectional.centerStart,
            child: Row(
              children: [
                Expanded(
                  child: Text(text, style: ApType.sub.copyWith(color: color)),
                ),
                Icon(ApIcons.chevronRight, size: 16, color: color),
              ],
            ),
          ),
        ),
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
