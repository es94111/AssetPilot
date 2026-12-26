// 每張圖共用的外框：結論、讀數、看表格、讀取中、沒有資料、只有一筆、讀取失敗。
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import '../../l10n.dart';
import 'chart_parts.dart';
import 'chart_scrub.dart';
import 'chart_theme.dart';

/// 資料的狀態。已經有資料時再讀取，會留著舊圖並寫「更新中」。
@immutable
class ApChartState {
  const ApChartState.ready() : loading = false, error = null, onRetry = null;
  const ApChartState.loading() : loading = true, error = null, onRetry = null;

  /// 讀取失敗。[message] 說清楚資料有沒有事，沒給就用預設的句子。
  const ApChartState.failed({String message = '', this.onRetry})
    : loading = false,
      error = message;

  final bool loading;
  final String? error;
  final VoidCallback? onRetry;
}

/// 外框本身。各種圖只要提供怎麼畫、第幾點怎麼念。
class ApChartFrame extends StatefulWidget {
  const ApChartFrame({
    super.key,
    required this.state,
    required this.height,
    required this.count,
    required this.hasData,
    required this.plot,
    required this.indexAt,
    required this.title,
    required this.readings,
    required this.semanticsLabel,
    this.heading,
    this.summary,
    this.hidden = false,
    this.legend,
    this.single,
    this.table,
    this.emptyText,
    this.emptyAction,
    this.initial,
    this.onActivate,
    this.onPick,
    this.onSelected,
    this.exposePoints = true,
    this.skeleton,
  });

  final ApChartState state;

  /// 繪圖區的高度，每種狀態都一樣高，畫面不會跳。
  final double height;
  final int count;
  final bool hasData;

  final Widget Function(BuildContext context, int? selected, double progress)
  plot;
  final int? Function(Offset position, Size size) indexAt;

  /// 第幾點的標題，通常是日期。
  final String Function(int index) title;
  final List<ApReading> Function(int index) readings;
  final String semanticsLabel;

  /// 標題，和「看表格」同一列。外面的卡片已經有標題時不用給。
  final String? heading;

  /// 圖上方的一句結論。隱藏金額時不顯示，因為裡面可能有金額。
  final String? summary;
  final bool hidden;

  /// 圖例，拿到選到的那一點就把數值寫在名稱旁邊。有圖例時，上方的讀數只寫日期。
  final Widget Function(int? index)? legend;

  /// 只有一筆資料時，代替圖的內容。
  final Widget? single;
  final ApChartTable? table;
  final String? emptyText;
  final Widget? emptyAction;
  final int? initial;

  /// 再點一次選到的那一點時要打開什麼。
  final ValueChanged<int>? onActivate;

  /// 點了哪一點，見 [ApChartScrub.onPick]。
  final ValueChanged<int>? onPick;

  /// 選到某一點時通知外面，拖曳經過的也算。放手後圖上的讀數會消失，外面可以把那一點留著。
  final ValueChanged<int>? onSelected;
  final bool exposePoints;
  final Widget? skeleton;

  @override
  State<ApChartFrame> createState() => _ApChartFrameState();
}

class _ApChartFrameState extends State<ApChartFrame> {
  int? _selected;
  bool _table = false;

  @override
  void didUpdateWidget(ApChartFrame old) {
    super.didUpdateWidget(old);
    if (_selected != null && _selected! >= widget.count) _selected = null;
  }

  void _toggle() => setState(() {
    _table = !_table;
    _selected = null;
  });

  @override
  Widget build(BuildContext context) {
    final w = widget;
    if (!w.hasData) {
      if (w.state.loading) {
        return ApDelayed(
          height: w.height,
          child: SizedBox(
            height: w.height,
            child: w.skeleton ?? const ApChartSkeleton(),
          ),
        );
      }
      return ApChartMessage(
        height: w.height,
        text: w.state.error == null
            ? w.emptyText ?? trKey('uiAppChartNoData')
            : w.state.error!.isEmpty
            ? trKey('uiAppChartFailed')
            : w.state.error!,
        action: w.state.error == null
            ? w.emptyAction
            : w.state.onRetry == null
            ? null
            : ApChartButton(
                label: trKey('uiAppChartRetry'),
                onTap: w.state.onRetry!,
              ),
      );
    }

    final table = w.single == null ? w.table : null;
    final button = table == null
        ? null
        : ApChartButton(
            label: trKey(
              _table ? 'uiAppChartShowChart' : 'uiAppChartShowTable',
            ),
            onTap: _toggle,
          );
    final header = w.single != null
        ? null
        : _Header(
            summary: w.state.loading
                ? trKey('uiAppChartUpdating')
                : w.hidden
                ? trKey('uiAppChartHiddenNote')
                : w.state.error != null
                ? trKey('uiAppChartStale')
                : w.summary,
            title: w.title,
            // 有圖例時，每條線的數值寫在圖例裡
            readings: (i) => [
              for (final r in w.readings(i))
                if (w.legend == null || r.color == null) r,
            ],
            count: w.count,
            selected: _selected,
            button: w.heading == null ? button : null,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (w.heading != null)
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    w.heading!,
                    style: chartText(
                      context,
                      ApType.section,
                      ApChartTheme.of(context).text,
                    ),
                  ),
                ),
              ),
              if (button != null) ...[const SizedBox(width: 12), button],
            ],
          ),
        ?header,
        if (_table && table != null)
          ApChartTableView(table: table, maxHeight: w.height + 120)
        else if (w.single != null)
          Semantics(
            label: w.semanticsLabel,
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: w.height),
              child: w.single,
            ),
          )
        else ...[
          if (w.legend != null)
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Stack(
                  children: [
                    // 先用有數值的樣子佔好位置，選取時高度不會跳
                    Visibility(
                      visible: false,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: w.legend!(w.count - 1),
                    ),
                    w.legend!(_selected),
                  ],
                ),
              ),
            ),
          ApChartScrub(
            count: w.count,
            indexAt: w.indexAt,
            selected: _selected,
            onSelected: (i) {
              if (i == _selected) return;
              setState(() => _selected = i);
              if (i != null) w.onSelected?.call(i);
            },
            initial: w.initial,
            onActivate: w.onActivate,
            onPick: w.onPick,
            semanticsLabel: w.semanticsLabel,
            exposePoints: w.exposePoints,
            describe: (i) => [
              w.title(i),
              for (final r in w.readings(i))
                [?r.name, if (r.value.isNotEmpty) r.value].join(' '),
            ].join('，'),
            actions: {
              if (table != null)
                CustomSemanticsAction(label: trKey('uiAppChartShowTable')):
                    _toggle,
            },
            child: RepaintBoundary(
              child: ApReveal(
                builder: (context, progress) => SizedBox(
                  height: w.height,
                  width: double.infinity,
                  child: w.plot(context, _selected, progress),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// 結論與讀數共用同一塊地方。看不見的那份也參與排版，選取時高度不會跳。
class _Header extends StatelessWidget {
  const _Header({
    required this.summary,
    required this.title,
    required this.readings,
    required this.count,
    required this.selected,
    required this.button,
  });

  final String? summary;
  final String Function(int) title;
  final List<ApReading> Function(int) readings;
  final int count;
  final int? selected;
  final Widget? button;

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    Widget reading(int i) => ApReadingLine(title: title(i), items: readings(i));
    final at = selected;
    final area = Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [
        if (summary != null)
          Visibility(
            visible: at == null,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: Text(
              summary!,
              style: chartText(
                context,
                ApType.sub,
                palette.text2,
                FontWeight.w500,
              ),
            ),
          ),
        ExcludeSemantics(
          child: Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: reading(count - 1),
          ),
        ),
        if (at != null)
          Positioned.fill(
            child: ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width - 64,
                  ),
                  child: reading(at),
                ),
              ),
            ),
          ),
      ],
    );
    return Padding(
      padding: EdgeInsets.only(bottom: button == null ? 12 : 4),
      child: Row(
        children: [
          Expanded(child: area),
          if (button != null) ...[const SizedBox(width: 12), button!],
        ],
      ),
    );
  }
}
