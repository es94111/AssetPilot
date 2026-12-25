// 航線的表格版。
import 'package:flutter/widgets.dart';

import '../../l10n.dart';
import '../money_format.dart';
import 'chart_parts.dart';
import 'chart_theme.dart';
import 'route_data.dart';

/// 前一個月怎麼稱呼。看過去的月份時寫「上月」會以為是現在的上個月，所以寫月份。
extension ApRoutePrevious on ApRouteData {
  String get previousName => current
      ? trKey('uiAppChartLastMonth')
      : trKey('uiAppChartMonthName', {'month': previousMonth});

  String get previousSameDay => current
      ? trKey('uiAppChartLastMonthSameDay')
      : trKey('uiAppChartMonthSameDay', {'month': previousMonth});
}

/// 航線的表格版，放進底部面板或對話框。
class ApRouteTable extends StatelessWidget {
  const ApRouteTable({
    super.key,
    required this.data,
    this.hidden = false,
    this.maxHeight = 480,
  });

  final ApRouteData data;
  final bool hidden;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    String money(num v) => hidden ? hiddenAmount : formatMoney(v);
    final cum = data.cum;
    return ApChartTableView(
      maxHeight: maxHeight,
      table: ApChartTable(
        columns: [
          trKey('uiAppChartDate'),
          trKey('uiAppChartThatDay'),
          trKey('uiAppChartCumulative'),
          if (data.hasPrevious) data.previousSameDay,
        ],
        rows: [
          for (var d = data.lastDay; d >= 1; d--)
            [
              chartDay(DateTime(data.year, data.month, d)),
              money(d <= data.daily.length ? data.daily[d - 1] : 0),
              money(cum[d - 1]),
              if (data.hasPrevious) money(data.previousAt(d)),
            ],
        ],
      ),
    );
  }
}
