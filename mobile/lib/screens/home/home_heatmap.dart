import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/chart_theme.dart' show chartDay;
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import 'home_actions.dart';
import 'home_cards.dart';
import 'home_data.dart';

/// 每日消費：點一天，下面寫那天花多少，再決定要不要看明細。再點一次同一天也會
/// 打開。
class HomeHeatmap extends StatefulWidget {
  const HomeHeatmap({
    super.key,
    required this.data,
    required this.month,
    required this.hidden,
    required this.actions,
  });

  /// 還在讀的時候是 null，先照 [month] 留好一樣高的位置。
  final HomeData? data;
  final DateTime month;
  final bool hidden;
  final HomeActions actions;

  @override
  State<HomeHeatmap> createState() => _HomeHeatmapState();
}

class _HomeHeatmapState extends State<HomeHeatmap> {
  DateTime? _chosen;

  num _spent(HomeData data, int day) =>
      day <= data.daily.length ? data.daily[day - 1] : 0;

  /// 合計、幾天有花錢。隱藏金額時圖表不會寫這一句。
  String _summary(HomeData data) {
    final spent = data.daily.where((v) => v > 0).length;
    if (spent == 0) return trKey('uiChartNoSpendYet');
    final total = data.daily.fold<num>(0, (sum, v) => sum + v);
    return '${trKey('uiChartTotal')} ${formatMoney(total)} · '
        '${trKey('uiChartSpentDays', {'count': spent})}';
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final month = widget.month;
    // 換了月份，之前選的那一天就不算了。
    final chosen = _chosen?.year == month.year && _chosen?.month == month.month
        ? _chosen!.day
        : null;
    // 本月還沒選時先寫今天。
    final day =
        chosen ?? (data != null && data.current ? data.today.day : null);
    final hint = Text(
      trKey('uiAppHomeHeatmapHint'),
      style: ApType.sub.copyWith(color: context.ap.text2),
    );
    return ApCard(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            padding: homeHeaderPadding,
            title: trKey('uiAppHomeHeatmap'),
            link: trKey('uiHomeHeatmapCalendar'),
            onLink: widget.actions.openCalendar,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: data == null
                ? _Waiting(month)
                : ApHeatmap(
                    summary: _summary(data),
                    year: month.year,
                    month: month.month,
                    daily: data.daily,
                    today: data.current ? data.today.day : null,
                    hidden: widget.hidden,
                    selected: chosen,
                    onSelectDay: (day) => setState(
                      () => _chosen = DateTime(month.year, month.month, day),
                    ),
                    onOpenDay: widget.actions.openDay,
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 0),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: context.ap.line)),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: ApLayout.touch),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  heightFactor: 1,
                  child: SizedBox(
                    width: double.infinity,
                    child: data == null || day == null
                        ? hint
                        : _Day(
                            date: DateTime(month.year, month.month, day),
                            future: day > data.daily.length,
                            spent: _spent(data, day),
                            onOpen: () => widget.actions.openDay(day),
                          ),
                  ),
                ),
              ),
            ),
          ),
          // 還沒選時說明寫在上面那一行，這裡留著位置，選了之後高度才不會跳。
          Visibility.maintain(
            visible: day != null,
            child: ExcludeSemantics(
              excluding: day == null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: hint,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 選到的那一天：`12/22 週二　1,320　　看這天 ›`。
class _Day extends StatelessWidget {
  const _Day({
    required this.date,
    required this.future,
    required this.spent,
    required this.onOpen,
  });

  final DateTime date;
  final bool future;
  final num spent;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final name = chartDay(date);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          liveRegion: true,
          child: MergeSemantics(
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(name, style: ApType.body.copyWith(color: p.text2)),
                if (spent > 0)
                  ApMoney(spent, style: ApType.amountRow)
                else
                  Text(
                    trKey(future ? 'uiChartNotYet' : 'uiChartNoSpend'),
                    style: ApType.body,
                  ),
              ],
            ),
          ),
        ),
        if (spent > 0)
          ApLink(
            label: trKey('uiHomeHeatmapOpen'),
            semanticsLabel: '$name，${trKey('uiHomeHeatmapOpen')}',
            onTap: onOpen,
          ),
      ],
    );
  }
}

/// 和真的月曆差不多高。
class _Waiting extends StatelessWidget {
  const _Waiting(this.month);

  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final weeks = ((DateTime(month.year, month.month).weekday - 1 + days) / 7)
        .ceil();
    return ApSkeleton(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(
            height: ApLayout.touch + 4,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ApBone(width: 160),
            ),
          ),
          const SizedBox(height: 24),
          for (var i = 0; i < weeks; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: 4),
              child: ApBone(height: 44),
            ),
        ],
      ),
    );
  }
}
