// 圖表共用的小零件：文字、按鈕、讀數、色塊、骨架、訊息、表格。
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import '../../l10n.dart';
import 'chart_theme.dart';

/// 讀數裡的一項：色塊、名稱、數值。
typedef ApReading = ({Color? color, String? name, String value});

/// 表格的內容，和圖同一份資料。
class ApChartTable {
  const ApChartTable({required this.columns, required this.rows});

  /// 欄名，第一欄通常是日期。
  final List<String> columns;
  final List<List<String>> rows;
}

/// 圖上的小按鈕，觸控範圍 48。
class ApChartButton extends StatelessWidget {
  const ApChartButton({
    super.key,
    required this.label,
    required this.onTap,
    this.color,
  });

  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? ApChartTheme.of(context).accentText;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onTap();
              return null;
            },
          ),
        },
        child: Builder(
          builder: (context) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(
                minHeight: ApLayout.touch,
                minWidth: ApLayout.touch,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: Focus.of(context).hasPrimaryFocus
                  ? BoxDecoration(
                      border: Border.all(
                        color: ApChartTheme.of(context).focus,
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(ApCorner.tag),
                    )
                  : null,
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  style: chartText(context, ApType.sub, tint, FontWeight.w600),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一行讀數：`12/8 週二　收盤 1,465`。
class ApReadingLine extends StatelessWidget {
  const ApReadingLine({
    super.key,
    required this.title,
    required this.items,
    this.color,
    this.softColor,
  });

  final String title;
  final List<ApReading> items;
  final Color? color, softColor;

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    final soft = chartText(
      context,
      ApType.sub,
      softColor ?? palette.text2,
      FontWeight.w500,
    );
    final strong = soft.copyWith(
      color: color ?? palette.text,
      fontWeight: FontWeight.w600,
    );
    return Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(title, style: soft),
        for (final r in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (r.color != null) ...[
                ApSwatch(color: r.color!),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (r.name != null)
                        TextSpan(text: '${r.name} ', style: soft),
                      TextSpan(text: r.value, style: strong),
                    ],
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// 圖例的色塊；[hatched] 是斜線，[dashed] 是虛線。
class ApSwatch extends StatelessWidget {
  const ApSwatch({super.key, required this.color, this.hatched = false});
  final Color color;
  final bool hatched;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 10 + (chartTextScale(context) - 1) * 6,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: hatched ? null : color,
        borderRadius: BorderRadius.circular(3),
        border: hatched ? Border.all(color: color, width: 1.5) : null,
        gradient: hatched
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: const Alignment(-0.2, -0.2),
                tileMode: TileMode.repeated,
                stops: const [0, 0.45, 0.45, 1],
                colors: [
                  color,
                  color,
                  color.withValues(alpha: 0),
                  color.withValues(alpha: 0),
                ],
              )
            : null,
      ),
    ),
  );
}

/// 讀取超過 300 毫秒才出現，避免一閃而過。
class ApDelayed extends StatefulWidget {
  const ApDelayed({super.key, required this.child, required this.height});
  final Widget child;
  final double height;

  @override
  State<ApDelayed> createState() => _ApDelayedState();
}

class _ApDelayedState extends State<ApDelayed> {
  late final Timer _timer = Timer(
    const Duration(milliseconds: 300),
    () => setState(() => _show = true),
  );
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _show ? widget.child : SizedBox(height: widget.height);
}

/// 讀取中：只畫安靜的橫線，不閃爍。
class ApChartSkeleton extends StatelessWidget {
  const ApChartSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final line = ApChartTheme.of(context).line;
    return Semantics(
      label: trKey('uiAppChartLoading'),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < 4; i++) ...[
            if (i > 0) const Spacer(),
            Container(height: 1, color: line),
          ],
          const SizedBox(height: 26),
        ],
      ),
    );
  }
}

/// 沒有資料或讀取失敗：淡格線上一句話，加一個動作。
class ApChartMessage extends StatelessWidget {
  const ApChartMessage({
    super.key,
    required this.height,
    required this.text,
    this.action,
  });

  final double height;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height, minWidth: double.infinity),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: palette.line),
            bottom: BorderSide(color: palette.line),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                text,
                textAlign: TextAlign.center,
                style: chartText(context, ApType.body, palette.text2),
              ),
              ?action,
            ],
          ),
        ),
      ),
    );
  }
}

/// 圖的表格版。最新的在最上面，超過一定高度就在裡面捲動。
class ApChartTableView extends StatelessWidget {
  const ApChartTableView({
    super.key,
    required this.table,
    required this.maxHeight,
  });

  final ApChartTable table;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    Widget row(List<String> cells, {bool head = false}) => MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: palette.line)),
        ),
        child: Row(
          children: [
            for (final (i, cell) in cells.indexed)
              Expanded(
                flex: i == 0 ? 5 : 4,
                child: Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
                  child: head || i == 0
                      ? Text(
                          cell,
                          textAlign: i == 0 ? TextAlign.start : TextAlign.end,
                          style: chartText(
                            context,
                            head ? ApType.sub : ApType.body,
                            head ? palette.text3 : palette.text2,
                          ),
                        )
                      // 數字放不下時縮小，不換行也不截斷
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            cell,
                            style: chartText(
                              context,
                              ApType.body,
                              palette.text,
                              FontWeight.w600,
                            ),
                          ),
                        ),
                ),
              ),
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row(table.columns, head: true),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: table.rows.length,
            itemBuilder: (_, i) => row(table.rows[i]),
          ),
        ),
      ],
    );
  }
}

/// 只有一筆：一個點、日期、數值，再說明什麼時候看得到走勢。
class ApSinglePoint extends StatelessWidget {
  const ApSinglePoint({
    super.key,
    required this.title,
    required this.value,
    required this.color,
    this.hint,
  });

  final String title, value;
  final Color color;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    return Center(
      heightFactor: 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: chartText(context, ApType.amountMid, palette.text),
            ),
          ),
          Text(title, style: chartText(context, ApType.sub, palette.text2)),
          const SizedBox(height: 8),
          Text(
            hint ?? trKey('uiAppChartSingleHint'),
            textAlign: TextAlign.center,
            style: chartText(context, ApType.sub, palette.text3),
          ),
        ],
      ),
    );
  }
}
