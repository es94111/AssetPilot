import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../recurring_screen.dart';
import '../reports/report_links.dart' show openTransactions;
import '../reports/report_words.dart' show fullDay;
import '../stocks/invest_text.dart' show sharesText;
import '../stocks_screen.dart';
import '../transaction_detail_screen.dart';
import '../transaction_form_screen.dart';
import '../transactions/tx_actions.dart' show txFetch;
import '../transactions/tx_filter.dart';
import 'calendar_model.dart';
import 'calendar_words.dart';
import 'day_cell.dart';

/// 選到的那一天：合計、每一個項目，和「記在這天」。
class DayPanel extends StatefulWidget {
  const DayPanel({
    super.key,
    required this.day,
    required this.today,
    required this.loading,
  });

  final CalendarDay day;
  final String today;
  final bool loading;

  @override
  State<DayPanel> createState() => _DayPanelState();
}

class _DayPanelState extends State<DayPanel> {
  bool _opening = false;

  CalendarDay get _day => widget.day;

  void _push(Widget page) => unawaited(
    Navigator.of(context)
        .push<void>(ApPageRoute<void>(builder: (_) => page)),
  );

  void _seeDay() {
    final day = DateTime.parse(_day.date);
    openTransactions(context, TxFilter(from: day, to: day));
  }

  /// 行事曆的資料不夠畫明細，先讀那一筆；讀不到時改開那天的清單。
  Future<void> _open(CalendarEvent event) async {
    if (_opening) return;
    _opening = true;
    final transaction = await txFetch(event.transactionId);
    _opening = false;
    if (!mounted) return;
    if (transaction == null) return _seeDay();
    unawaited(
      Navigator.of(context, rootNavigator: true).push<void>(
        ApPageRoute(
          builder: (_) => TransactionDetailScreen(
            transaction: transaction,
            categoryName: event.category,
            accountName: event.account,
          ),
        ),
      ),
    );
  }

  void _add() => unawaited(
    Navigator.of(context, rootNavigator: true).push<bool>(
      ApPageRoute(
        fullscreenDialog: true,
        builder: (_) =>
            TransactionFormScreen(initialDate: DateTime.parse(_day.date)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final events = _day.events;
    final canAdd = !ApiClient.instance.activeLedgerReadOnly;
    final add = ApButton.outline(
      label: trKey('uiCalendarAddHere'),
      icon: ApIcons.plus,
      onPressed: _add,
    );
    return ApCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(_day, widget.today),
          if (widget.loading)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ApSkeleton.rows(count: 3),
            )
          else if (events.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trKey('uiCalendarNoEvents'),
                    style: ApType.body.copyWith(color: p.text2),
                  ),
                  if (canAdd) ...[const SizedBox(height: 12), add],
                ],
              ),
            )
          else ...[
            for (final (index, event) in events.indexed) ...[
              if (index > 0)
                Divider(height: 1, color: p.line, indent: 68, endIndent: 16),
              _row(event),
            ],
            if (canAdd ||
                events.any((e) => e.kind == CalendarKind.transaction)) ...[
              Divider(height: 1, color: p.line),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    if (canAdd) add,
                    if (events.any((e) => e.kind == CalendarKind.transaction))
                      ApLink(label: trKey('uiCalendarSeeDay'), onTap: _seeDay),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _row(CalendarEvent event) {
    final detail = eventDetail(event);
    final subtitle = detail.isEmpty ? null : detail;
    if (event.kind == CalendarKind.dividend) {
      final shares = event.shares > 0
          ? ValueListenableBuilder(
              valueListenable: amountsHidden,
              builder: (_, _, _) => Text(
                trKey('uiCalendarShares', {'count': sharesText(event.shares)}),
              ),
            )
          : null;
      return ApRow(
        leading: const DashedBadge(ApIcons.circleDollarSign),
        title: eventTitle(event),
        subtitle: subtitle,
        amount: event.cash > 0
            ? ApMoney.flow(event.cash, ApFlow.income, currency: event.currency)
            : shares,
        note: event.cash > 0 ? shares : null,
        onTap: () => _push(const StocksScreen(tab: StocksTab.dividends)),
      );
    }
    final flow = event.isTransfer
        ? ApFlow.transfer
        : event.type == 'income'
        ? ApFlow.income
        : ApFlow.expense;
    final amount = event.amount == null
        ? null
        : ApMoney.flow(event.amount!, flow, currency: event.currency);
    if (event.kind == CalendarKind.recurring) {
      // 今天以後是預計；到期了還在這裡，代表還沒入帳。
      final later = event.date.compareTo(widget.today) > 0;
      return ApRow(
        leading: const DashedBadge(ApIcons.repeat),
        title: eventTitle(event),
        subtitle: subtitle,
        amount: amount,
        note: Text(
          trKey(later ? 'uiCalendarPlannedTag' : 'uiCalendarDueTag'),
          style: TextStyle(color: later ? context.ap.text2 : context.ap.warn),
        ),
        onTap: () => _push(const RecurringScreen()),
      );
    }
    return ApRow(
      leading: event.isTransfer
          ? const ApIconBadge(icon: ApIcons.arrowLeftRight)
          : ApCategoryBadge(
              name: event.category,
              kind: event.type == 'income' ? 'income' : 'expense',
            ),
      title: eventTitle(event),
      subtitle: subtitle,
      amount: amount,
      onTap: () => unawaited(_open(event)),
    );
  }
}

/// `12/24 週四　今天`，下面是那天的支出與收入。
class _Header extends StatelessWidget {
  const _Header(this.day, this.today);

  final CalendarDay day;
  final String today;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    Widget sum(String label, num value, ApFlow flow) => MergeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text(label, style: ApType.body.copyWith(color: p.text2)),
          Flexible(
            child: ApMoney.flow(
              value,
              flow,
              style: ApType.body.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            // 換一天時念出來，才知道下面換了內容。
            liveRegion: true,
            child: Text.rich(
              TextSpan(
                text: fullDay(day.date, today),
                children: [
                  if (day.date == today)
                    TextSpan(
                      text: '　${trKey('uiCoreToday')}',
                      style: ApType.body.copyWith(color: p.text2),
                    ),
                ],
              ),
              style: ApType.section,
            ),
          ),
          if (day.expense > 0 || day.income > 0) ...[
            const SizedBox(height: 2),
            Wrap(
              spacing: 16,
              children: [
                if (day.expense > 0)
                  sum(trKey('uiChartExpense'), day.expense, ApFlow.expense),
                if (day.income > 0)
                  sum(trKey('uiChartIncome'), day.income, ApFlow.income),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
