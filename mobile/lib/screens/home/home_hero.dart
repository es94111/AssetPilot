import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../brand.dart';
import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart';
import 'headline.dart';
import 'home_actions.dart';
import 'home_controller.dart';
import 'home_data.dart';

/// 頂欄：左邊帳本，右邊眼睛、搜尋、待處理。
class HomeBar extends StatelessWidget {
  const HomeBar({
    super.key,
    required this.color,
    required this.readOnly,
    required this.todoCount,
    required this.actions,
  });

  final Color color;
  final bool readOnly;
  final int todoCount;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    // 頂欄高度固定，字級再大也只放大到這裡放得下的程度。
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: LedgerName(
                builder: (context, name) => name == null
                    ? _alone()
                    : _ledger(name, actions.openLedgers),
              ),
            ),
          ),
          ApIconButton(
            icon: ApIcons.search,
            label: trKey('uiAppHomeSearch'),
            color: color,
            onPressed: actions.openSearch,
          ),
          ApHideAmountsButton(color: color),
          ApIconButton(
            icon: ApIcons.bell,
            label: todoCount > 0
                ? trKey('uiAppHomeTodoCount', {'count': todoCount})
                : trKey('uiAppHomeTodo'),
            badge: todoCount,
            color: color,
            onPressed: actions.openTodos,
          ),
        ],
      ),
    );
  }

  /// 只有一本帳的人不用看帳本名稱，左上只放標誌。
  Widget _alone() => Semantics(
    header: true,
    label: trKey('uiHomeTitle'),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _Mark(),
          if (readOnly) ...[
            const SizedBox(width: 8),
            _Tag(trKey('uiAppHomeReadOnly'), color),
          ],
        ],
      ),
    ),
  );

  Widget _ledger(String name, VoidCallback? open) => Semantics(
    button: open != null,
    header: true,
    hint: open == null ? null : trKey('ledgerSwitchTitle'),
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: open,
        borderRadius: BorderRadius.circular(ApCorner.control),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: ApLayout.touch),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _Mark(),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ApType.row.copyWith(
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (readOnly) ...[
                  const SizedBox(width: 8),
                  _Tag(trKey('uiAppHomeReadOnly'), color),
                ],
                if (open != null) ...[
                  const SizedBox(width: 8),
                  Icon(ApIcons.chevronDown, size: 18, color: color),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Mark extends StatelessWidget {
  const _Mark();

  @override
  Widget build(BuildContext context) => const ApIcon(ApIconName.logo, size: 28);
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: color.withValues(alpha: .5)),
      borderRadius: BorderRadius.circular(ApCorner.tag),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Text(text, maxLines: 1, style: ApType.tiny.copyWith(color: color)),
    ),
  );
}

/// 天空裡的內容：月份與大數字、一句話、航線。
class HomeHero extends StatelessWidget {
  const HomeHero({
    super.key,
    required this.home,
    required this.hidden,
    required this.readOnly,
    required this.offline,
    required this.actions,
  });

  final HomeController home;
  final bool hidden, readOnly, offline;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final data = home.data;
    final headline = data == null
        ? null
        : homeHeadline(data, hidden: hidden, readOnly: readOnly);
    final label =
        headline?.label ?? trKey('uiAppHomeMonth', {'month': home.month.month});
    final note = headline?.note.map((part) => part.text).join() ?? '';
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              Semantics(
                container: true,
                button: data != null,
                label: [
                  label,
                  if (headline != null)
                    hidden
                        ? trKey('uiAppAmountHidden')
                        : formatMoney(headline.value, symbol: true),
                  if (headline?.link == null && note.isNotEmpty) note,
                ].join('，'),
                hint: data == null ? null : trKey('uiAppHomeCalcOpen'),
                onTap: data == null ? null : actions.openBreakdown,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: data == null ? null : actions.openBreakdown,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: ApSkyHeadline(
                      label: label,
                      value: headline?.value,
                      hidden: hidden,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: -8,
                child: _MonthArrows(home: home, actions: actions),
              ),
            ],
          ),
          Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: ApRoute(
                  data: data == null ? null : routeDataOf(data),
                  hidden: hidden,
                  note: [
                    ...?headline?.note,
                    if (headline?.link != null) (text: ' ›', strong: true),
                  ],
                  state: home.failed && data == null
                      ? ApChartState.failed(
                          message: trKey(
                            home.serverOld
                                ? 'uiAppOldServerHome'
                                : offline
                                ? 'uiAppHomeFirstOffline'
                                : 'uiAppHomeFirstFailed',
                          ),
                          onRetry: actions.retry,
                        )
                      : const ApChartState.loading(),
                  onShowTable: actions.openRouteTable,
                ),
              ),
              if (headline?.link case final link?)
                Positioned(
                  left: 0,
                  top: 0,
                  child: Semantics(
                    button: true,
                    label: note,
                    excludeSemantics: true,
                    onTap: () => _follow(link),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _follow(link),
                      // 用看不見的同一句話決定可以按多寬。
                      child: Container(
                        constraints: BoxConstraints(
                          minHeight: ApLayout.touch,
                          maxWidth: math.max(
                            120,
                            MediaQuery.sizeOf(context).width - 64,
                          ),
                        ),
                        padding: EdgeInsets.only(top: 2, right: 12 * scale),
                        child: Opacity(
                          opacity: 0,
                          child: Text('$note ›', style: ApType.body),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _follow(HomeNoteLink link) => switch (link) {
    HomeNoteLink.categories => actions.showSpending(),
    HomeNoteLink.budget => actions.openBudget(),
  };
}

/// 航線要的數字。今天以後才發生的支出已經算在「已花」裡，畫成還沒到的那一段，
/// 圖上剩下的錢才會和大數字一樣。
ApRouteData routeDataOf(HomeData d) {
  final fixed = <int, num>{};
  if (d.current) {
    for (final item in d.upcoming.items) {
      if (item.income || item.date.month != d.month.month) continue;
      fixed.update(
        item.date.day,
        (sum) => sum + item.amount,
        ifAbsent: () => item.amount,
      );
    }
  }
  final hasPrevious = d.previousDaily.any((v) => v > 0);
  return ApRouteData(
    year: d.month.year,
    month: d.month.month,
    daily: d.daily,
    today: d.current ? d.today.day : null,
    previousDaily: hasPrevious ? d.previousDaily : const [],
    previousExpense: hasPrevious ? d.previousExpense : null,
    budget: d.budget?.total,
    fixedLeft: (d.budget?.fixedLeft ?? 0) + d.expenseAfterToday,
    fixedByDay: fixed,
    income: d.income,
  );
}

class _MonthArrows extends StatelessWidget {
  const _MonthArrows({required this.home, required this.actions});

  final HomeController home;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final color = ApSkyScope.of(context).text;
    Widget arrow(IconData icon, String label, VoidCallback? onTap) =>
        IconButton(
          tooltip: label,
          onPressed: onTap,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          // 圖示往上靠，和左邊的「12 月還能花」同一條線。
          alignment: const Alignment(0, -.35),
          icon: Icon(icon, size: 22),
          color: color,
          disabledColor: color.withValues(alpha: .35),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        arrow(
          ApIcons.chevronLeft,
          trKey('dashboardFiltersPreviousMonth'),
          () => actions.shiftMonth(-1),
        ),
        arrow(
          ApIcons.chevronRight,
          trKey('dashboardFiltersNextMonth'),
          home.isCurrent ? null : () => actions.shiftMonth(1),
        ),
      ],
    );
  }
}
