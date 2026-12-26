import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import 'home_actions.dart';
import 'home_controller.dart';

/// 首頁最上面的月份：`‹ 2026 年 12 月 ›`，不是本月時右邊多「回到本月」。
///
/// 年月一直看得到。文字的位置照最寬的月份留，箭頭不會跟著月份或按鈕移動，連按
/// 才不會按錯。
class HomeMonthSwitch extends StatelessWidget {
  const HomeMonthSwitch({super.key, required this.home, required this.actions});

  final HomeController home;
  final HomeActions actions;

  String _name(int year, int month) =>
      trKey('uiShellMonthLabel', {'year': year, 'month': month});

  /// 換完唸出現在是哪個月。Android 由 `liveRegion` 唸，iPhone 要自己說。
  void _go(BuildContext context, VoidCallback change) {
    change();
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    SemanticsService.sendAnnouncement(
      View.of(context),
      _name(home.month.year, home.month.month),
      Directionality.of(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = ApSkyScope.of(context).text;
    final month = home.month;
    final style = ApType.row.copyWith(
      color: color,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget arrow(
      IconData icon,
      String label,
      VoidCallback? change, [
      Alignment alignment = Alignment.center,
    ]) => IconButton(
      tooltip: label,
      onPressed: change == null ? null : () => _go(context, change),
      padding: EdgeInsets.zero,
      alignment: alignment,
      constraints: const BoxConstraints.tightFor(
        width: ApLayout.touch,
        height: ApLayout.touch,
      ),
      icon: Icon(icon, size: 22),
      color: color,
      disabledColor: color.withValues(alpha: .35),
    );
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            arrow(
              ApIcons.chevronLeft,
              trKey('dashboardFiltersPreviousMonth'),
              () => actions.shiftMonth(-1),
              // 圖示和下面的字對齊，按得到的範圍不變。
              const Alignment(-.6, 0),
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Visibility.maintain(
                      visible: false,
                      child: ExcludeSemantics(
                        child: Text(_name(month.year, 12), style: style),
                      ),
                    ),
                    Semantics(
                      liveRegion: defaultTargetPlatform != TargetPlatform.iOS,
                      child: Text(_name(month.year, month.month), style: style),
                    ),
                  ],
                ),
              ),
            ),
            arrow(
              ApIcons.chevronRight,
              trKey('dashboardFiltersNextMonth'),
              home.isCurrent ? null : () => actions.shiftMonth(1),
            ),
          ],
        ),
        if (!home.isCurrent)
          _Back(
            color: color,
            onTap: () => _go(context, actions.showCurrentMonth),
          ),
      ],
    );
  }
}

class _Back extends StatelessWidget {
  const _Back({required this.color, required this.onTap});

  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(ApCorner.control),
          child: Container(
            constraints: const BoxConstraints(minHeight: ApLayout.touch),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: color.withValues(alpha: .5)),
                borderRadius: BorderRadius.circular(ApCorner.control),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                child: Text(
                  trKey('uiShellMonthCurrent'),
                  style: ApType.sub.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
