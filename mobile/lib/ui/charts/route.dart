// 首頁的航線：本月累積花費飛向預算。
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import '../../l10n.dart';
import 'chart_frame.dart';
import 'chart_parts.dart';
import 'chart_labels.dart';
import '../money_format.dart';
import 'chart_scale.dart';
import 'chart_scrub.dart';
import 'chart_theme.dart';
import 'route_data.dart';
import 'route_painter.dart';
import 'route_scene.dart';
import 'route_table.dart';
import 'sky_hero.dart';

/// 首頁的航線。放在 `ApSkyHero` 或 `ApSkyPage.hero` 裡面，顏色跟著天空走。
class ApRoute extends StatefulWidget {
  const ApRoute({
    super.key,
    required this.data,
    this.note,
    this.hidden = false,
    this.state = const ApChartState.ready(),
    this.onShowTable,
    this.height,
  });

  /// 讀取中還沒有資料時是 null。
  final ApRouteData? data;

  /// 圖上方那句話，例如「平均每天約 **910**，還有 **8** 天」。拖曳時同一個位置改成讀數。
  /// `strong` 的部分用較深的顏色。隱藏金額時由呼叫的人換掉裡面的金額。
  final List<({String text, bool strong})>? note;

  /// 隱藏金額：標籤、讀數與報讀文字都變成五個點。
  final bool hidden;
  final ApChartState state;

  /// 打開表格（用 [ApRouteTable]）。給了之後報讀軟體會多一個「看表格」動作。
  final VoidCallback? onShowTable;

  /// 航線的高度，預設手機 114、平板 196，字級放大時會自動加高。
  final double? height;

  @override
  State<ApRoute> createState() => _ApRouteState();
}

class _ApRouteState extends State<ApRoute> {
  int? _day;
  ApRouteScene? _scene;
  Object? _sceneKey;

  String _money(num v) => widget.hidden ? hiddenAmount : formatMoney(v);

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final sky = ApSkyScope.of(context);
    final scale = chartTextScale(context);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final wide = width >= ApLayout.tablet;
        final height =
            (widget.height ?? (wide ? 196.0 : 114.0)) + (scale - 1) * 70;
        if (data == null) return _waiting(context, sky, height);
        return _chart(context, data, sky, width, height, wide);
      },
    );
  }

  // 讀取中與讀取失敗，高度和有資料時差不多
  Widget _waiting(BuildContext context, ApSky sky, double height) {
    final total = height + 80;
    final style = chartText(context, ApType.body, sky.text);
    if (widget.state.error case final error?) {
      return SizedBox(
        width: double.infinity,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: total),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                error.isEmpty ? trKey('uiAppChartFailed') : error,
                style: style,
              ),
              if (widget.state.onRetry case final retry?)
                ApChartButton(
                  label: trKey('uiAppChartRetry'),
                  onTap: retry,
                  color: sky.text,
                ),
            ],
          ),
        ),
      );
    }
    return ApDelayed(
      height: total,
      child: Semantics(
        label: trKey('uiAppChartLoading'),
        child: SizedBox(
          height: total,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              height: ApRoutePainter.barHeight,
              margin: const EdgeInsets.only(bottom: 30),
              decoration: BoxDecoration(
                color: sky.route.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(ApCorner.pill),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chart(
    BuildContext context,
    ApRouteData data,
    ApSky sky,
    double width,
    double height,
    bool wide,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final soft = chartText(context, ApType.sub, sky.text2, FontWeight.w500);
    final strong = soft.copyWith(color: sky.text, fontWeight: FontWeight.w600);
    final noteStyle = chartText(
      context,
      ApType.body,
      sky.text2,
      FontWeight.w500,
    );
    final noteStrong = noteStyle.copyWith(
      color: sky.text,
      fontWeight: FontWeight.w600,
    );
    final note = TextSpan(
      children: [
        for (final part
            in widget.note ?? const <({String text, bool strong})>[])
          TextSpan(
            text: part.text,
            style: part.strong ? noteStrong : noteStyle,
          ),
        if (widget.note == null) TextSpan(text: ' ', style: noteStyle),
      ],
    );
    final notePainter = TextPainter(
      text: note,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: width);
    final noteSize = widget.note == null
        ? Size(0, notePainter.height)
        : notePainter.size;

    final key = (
      data,
      width,
      height,
      scaler,
      sky,
      widget.hidden,
      noteSize,
      soft,
    );
    if (_sceneKey != key) {
      _sceneKey = key;
      _scene = _layout(
        data,
        width,
        height,
        wide,
        soft,
        strong,
        scaler,
        sky,
        noteSize,
      );
    }
    final scene = _scene!;
    final last = data.lastDay;
    if (_day != null && _day! > last) _day = null;
    final day = _day;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ApChartScrub(
          count: last,
          indexAt: (p, _) => xToDay(p.dx, data.daysInMonth, width, last) - 1,
          selected: day == null ? null : day - 1,
          onSelected: (i) {
            final next = i == null ? null : i + 1;
            if (next != _day) setState(() => _day = next);
          },
          semanticsLabel: _summary(data),
          describe: (i) => _describe(data, i + 1),
          actions: {
            if (widget.onShowTable != null)
              CustomSemanticsAction(label: trKey('uiAppChartShowTable')):
                  widget.onShowTable!,
          },
          child: SizedBox(
            height: scene.origin + height + ApRoutePainter.barHeight + 4,
            child: ExcludeSemantics(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ApReveal(
                      builder: (context, progress) => CustomPaint(
                        painter: ApRoutePainter(
                          scene: scene,
                          sky: sky,
                          progress: progress,
                          selected: day,
                          lineWidth: wide ? 3 : 2.5,
                          planeLine: apSkyPalette(sky).planeLine,
                        ),
                      ),
                    ),
                  ),
                  if (day == null)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: Text.rich(note),
                    )
                  else
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: notePainter.height,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: ApReadingLine(
                          title: '${data.month}/$day',
                          color: sky.text,
                          softColor: sky.text2,
                          items: _readings(data, day),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: _Legend(
            entries: [
              // 飛機旁邊已經標了超出多少，這裡就不重複
              for (final e in _legend(data, wide))
                if (!e.$3 || !scene.shows('over')) e,
            ],
            sky: sky,
          ),
        ),
      ],
    );
  }

  ApRouteScene _layout(
    ApRouteData data,
    double width,
    double height,
    bool wide,
    TextStyle soft,
    TextStyle strong,
    TextScaler scaler,
    ApSky sky,
    Size noteSize,
  ) {
    final planeSize = wide ? 36.0 : 32.0;
    final geometry = ApRouteGeometry(data, width, height);
    final limit = data.limit;
    final budget = limit == null
        ? null
        : trKey('uiAppChartBudget', {'amount': _money(limit)});
    // 那句話和「預算」並排放得下就共用一行，放不下才往下推
    var origin = noteSize.height + 12;
    final top = geometry.target?.dy ?? geometry.budgetY;
    if (budget != null && top != null) {
      final label = chartLabel(budget, strong, scaler);
      final need = label.height + 12 - top;
      final fits = noteSize.width + 16 + label.width <= width;
      if (geometry.target != null && !fits && need > 0) {
        origin = noteSize.height + math.max(12, need + 4);
      } else if (geometry.target == null && data.current) {
        // 會超出時「預算」在線的左上方，就在那句話正下面，中間至少空 8
        origin = noteSize.height + math.max(12, label.height + 4 + 8 - top);
      }
    }
    final ticks = niceTicks(0, geometry.top, fromZero: true).values;
    return ApRouteScene(
      geometry: geometry,
      style: soft,
      strong: strong,
      scaler: scaler,
      origin: origin,
      noteRect: Rect.fromLTWH(
        0,
        -origin,
        noteSize.width,
        noteSize.height + (noteSize.isEmpty ? 0 : 8),
      ),
      planeSize: planeSize,
      dotGap: wide ? 8 : 7,
      warn: apSkyPalette(sky).warn,
      onWarn: apSkyIsDark(sky) ? ApPalette.dark.planeLine : ApSky.planeBody,
      texts: ApRouteTexts(
        budget: budget,
        budgetShort: limit == null || widget.hidden
            ? null
            : trKey('uiAppChartBudget', {'amount': formatShort(limit)}),
        over: _legend(
          data,
          wide,
        ).where((e) => e.$3).map((e) => '${e.$1} ${e.$2}').firstOrNull,
        today: data.current ? trKey('uiAppChartToday') : null,
        compare: _compare(data),
        previous: data.hasPrevious ? data.previousName : null,
        lastDay: trKey('uiAppChartDayOfMonth', {'day': data.daysInMonth}),
        axis: {
          if (wide && !widget.hidden && geometry.top > 1)
            for (final v in ticks)
              if (v > 0 && v < geometry.top * 0.97) v: formatShort(v),
        },
        days: {
          if (wide)
            for (final d in const [8, 15, 22])
              d: trKey('uiAppChartDayOfMonth', {'day': d}),
        },
      ),
    );
  }

  String? _compare(ApRouteData data) {
    final v = data.versus;
    if (v == null) return null;
    final amount = {'amount': _money(v.abs())};
    if (v.round() == 0) {
      return data.current
          ? trKey('uiAppChartSameThanLast')
          : trKey('uiAppChartSameThanPrevious');
    }
    if (v < 0) {
      return data.current
          ? trKey('uiAppChartLessThanLast', amount)
          : trKey('uiAppChartLessThanPrevious', amount);
    }
    return data.current
        ? trKey('uiAppChartMoreThanLast', amount)
        : trKey('uiAppChartMoreThanPrevious', amount);
  }

  List<_Entry> _legend(ApRouteData data, bool wide) {
    final left = data.left;
    final fixed = data.current ? data.fixedLeft : 0;
    return [
      (trKey('uiAppChartSpent'), _money(data.spent + data.later), false),
      if (left == null) ...[
        if (data.income case final income?)
          (trKey('uiChartIncome'), _money(income), false),
      ] else ...[
        if (fixed > 0) (trKey('uiAppChartKept'), _money(fixed), false),
        // 包含先記好的，和主數字同一個判斷。
        if (data.spent + data.later > data.limit!)
          (
            trKey('uiAppChartExceeded'),
            _money(data.spent + data.later - data.limit!),
            true,
          )
        else if (left < 0)
          (trKey('uiAppChartWillExceed'), _money(-left), true)
        else if (wide || fixed <= 0)
          (
            trKey(data.current ? 'uiAppChartCanSpend' : 'uiAppChartRemaining'),
            _money(left),
            false,
          ),
      ],
    ];
  }

  List<ApReading> _readings(ApRouteData data, int day) => [
    (
      color: null,
      name: trKey('uiAppChartCumulative'),
      value: _money(data.cum[day - 1]),
    ),
    (
      color: null,
      name: trKey('uiAppChartThatDay'),
      value: _money(day <= data.daily.length ? data.daily[day - 1] : 0),
    ),
    if (data.hasPrevious)
      (
        color: null,
        name: data.previousSameDay,
        value: _money(data.previousAt(day)),
      ),
  ];

  String _describe(ApRouteData data, int day) => [
    '${data.month} 月 $day 日',
    if (day == data.today) trKey('uiAppChartToday'),
    for (final r in _readings(data, day)) '${r.name} ${r.value}',
  ].join('，');

  String _summary(ApRouteData data) => [
    trKey(
      data.current ? 'uiAppChartRouteSummary' : 'uiAppChartRouteSummaryPast',
      {'month': '${data.month}', 'amount': _money(data.spent)},
    ),
    if (data.limit != null)
      trKey('uiAppChartBudget', {'amount': _money(data.limit!)}),
    for (final (label, value, _) in _legend(data, true).skip(1))
      '$label $value',
    ?_compare(data),
  ].join('，');
}

typedef _Entry = (String label, String value, bool warn);

// 長條下面的說明：第一項靠左，其他靠右；放不下就換行，不縮小也不截斷。
class _Legend extends StatelessWidget {
  const _Legend({required this.entries, required this.sky});
  final List<_Entry> entries;
  final ApSky sky;

  @override
  Widget build(BuildContext context) {
    final warn = apSkyPalette(sky).warn;
    final soft = chartText(context, ApType.sub, sky.text2, FontWeight.w500);
    Widget one(_Entry e) => Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${e.$1} ',
            style: e.$3 ? soft.copyWith(color: warn) : soft,
          ),
          TextSpan(
            text: e.$2,
            style: soft.copyWith(
              color: e.$3 ? warn : sky.text,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 16,
      runSpacing: 2,
      children: [
        one(entries.first),
        if (entries.length > 1)
          Wrap(
            spacing: 14,
            runSpacing: 2,
            children: [for (final e in entries.skip(1)) one(e)],
          ),
      ],
    );
  }
}
