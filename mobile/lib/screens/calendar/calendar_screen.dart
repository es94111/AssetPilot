import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart';
import '../plan/plan_widgets.dart';
import '../reports/report_model.dart' show ReportRange, dayOf;
import '../reports/report_words.dart' show monthName, rangeText;
import 'calendar_grid.dart';
import 'calendar_model.dart';
import 'calendar_source.dart';
import 'calendar_summary.dart';
import 'day_panel.dart';

/// 行事曆：每天花多少、哪天有固定收支與股利，點一天看那天的內容。
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  final _source = CalendarSource();
  final _scroll = ScrollController();
  final _panel = GlobalKey();

  @override
  void initState() {
    super.initState();
    _source.start();
  }

  @override
  void dispose() {
    _source.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 點了日子，下面的內容卻在畫面外時，往上捲到看得見標題和第一筆。
  void _pick(String day) {
    _source.show(day: day);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final panel = _panel.currentContext?.findRenderObject();
      if (!mounted || panel is! RenderBox || !_scroll.hasClients) return;
      final page = context.findRenderObject()! as RenderBox;
      final top = panel.localToGlobal(Offset.zero, ancestor: page).dy;
      final room = MediaQuery.textScalerOf(context).scale(130);
      final hidden =
          top + room - (page.size.height - ApScaffold.bottomPadding(context));
      if (hidden <= 0) return;
      final to = (_scroll.offset + hidden).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(to);
      _scroll.animateTo(to, duration: ApTime.toggle, curve: ApTime.ease);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _source,
      ApiClient.instance.activeLedgerReadOnlyChanges,
    ]),
    builder: (context, _) => ApScaffold(
      titleWidget: LedgerPageTitle(trKey('featuresCalendarTitle')),
      actions: [
        if (_source.day != _source.today)
          ApButton.text(
            label: trKey('uiCoreToday'),
            onPressed: () => _source.show(day: _source.today),
          ),
        const ApHideAmountsButton(),
      ],
      body: LayoutBuilder(builder: _body),
    ),
  );

  Widget _body(BuildContext context, BoxConstraints box) {
    final wide =
        box.maxWidth >= planTwoColumns &&
        MediaQuery.textScalerOf(context).scale(16) < 22;
    final width = wide ? ApLayout.content : ApLayout.form;
    final side = ((box.maxWidth - width) / 2).clamp(0.0, double.infinity);
    final loaded = _source.current != null;
    final children = [
      _Toolbar(source: _source, wide: wide),
      if (!loaded && _source.error != null)
        PlanFailed(error: _source.error, onRetry: _source.load)
      else ...[
        if (_source.error != null)
          PlanStale(
            error: _source.error,
            at: _source.savedAt,
            onRetry: _source.loading ? null : _source.load,
          ),
        ..._content(loaded, wide),
      ],
    ];
    return ApRefresh(
      onRefresh: _source.load,
      child: ListView.separated(
        key: const PageStorageKey('calendar'),
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          side + 16,
          8,
          side + 16,
          ApScaffold.bottomPadding(context),
        ),
        itemCount: children.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, index) => children[index],
      ),
    );
  }

  List<Widget> _content(bool loaded, bool wide) {
    final (:today, :view, :anchor) = (
      today: _source.today,
      view: _source.view,
      anchor: _source.anchor,
    );
    final days = _source.days;
    final own = days.where((day) => _source.inside(day.date)).toList();
    final selected = days.firstWhere((day) => day.date == _source.day);
    final month = view == CalendarView.month;
    final grid = ApCard(
      padding: EdgeInsets.all(wide ? 16 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CalendarGrid(
            days: days,
            view: view,
            today: today,
            selected: _source.day,
            inside: _source.inside,
            onSelect: _pick,
            onMove: _source.move,
          ),
          CalendarLegend(days),
        ],
      ),
    );
    final panel = DayPanel(
      key: _panel,
      day: selected,
      today: today,
      loading: !loaded,
    );
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: loaded
            ? CalendarSummary(
                totals: summarize(own, today),
                name: anchor == today
                    ? trKey(
                        month ? 'uiCalendarThisMonth' : 'uiCalendarThisWeek',
                      )
                    : month
                    ? monthName(anchor, today)
                    : rangeText(
                        ReportRange(days.first.date, days.last.date),
                        today,
                      ),
                future: own.first.date.compareTo(today) > 0,
              )
            : const ApSkeleton(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 4),
                    child: ApBone(width: 220),
                  ),
                ),
              ),
      ),
      if (wide)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 5, child: grid),
            const SizedBox(width: 16),
            Expanded(flex: 3, child: panel),
          ],
        )
      else ...[
        grid,
        panel,
      ],
    ];
  }
}

/// `‹ 2026 年 12 月 ›`、月或週。
class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.source, required this.wide});

  final CalendarSource source;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final month = source.view == CalendarView.month;
    final anchor = dayOf(source.anchor);
    final dates = calendarDates(source.anchor, source.view);
    final title = month
        ? trKey('uiShellMonthLabel', {
            'year': anchor.year,
            'month': anchor.month,
          })
        : rangeText(ReportRange(dates.first, dates.last), source.today);
    final large = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final step = Row(
      children: [
        ApIconButton(
          icon: ApIcons.chevronLeft,
          label: trKey(
            month ? 'uiCalendarPreviousMonth' : 'uiCalendarPreviousWeek',
          ),
          onPressed: () => source.move(-1),
        ),
        Flexible(
          child: ConstrainedBox(
            // 換到位數不同的月份時，右邊的箭頭不會跑掉。
            constraints: BoxConstraints(
              minWidth: MediaQuery.textScalerOf(context).scale(112),
            ),
            child: Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: ApType.section,
              ),
            ),
          ),
        ),
        ApIconButton(
          icon: ApIcons.chevronRight,
          label: trKey(month ? 'uiCalendarNextMonth' : 'uiCalendarNextWeek'),
          onPressed: () => source.move(1),
        ),
      ],
    );
    final view = Semantics(
      container: true,
      label: trKey('featuresCalendarViewMode'),
      child: ApSegmented<CalendarView>(
        options: [
          (CalendarView.month, trKey('featuresCalendarMonth')),
          (CalendarView.week, trKey('featuresCalendarWeek')),
        ],
        value: source.view,
        onChanged: (value) => source.show(view: value),
      ),
    );
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [view, const SizedBox(height: 4), step],
      );
    }
    return Row(
      children: [
        Expanded(child: step),
        SizedBox(width: wide ? 200 : 104, child: view),
      ],
    );
  }
}
