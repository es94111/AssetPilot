import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../api/invoices_api.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanPick;
import '../transactions/tx_filter.dart' show txToday;
import 'invoice_match.dart';
import 'invoice_models.dart';
import 'invoice_words.dart';
import 'invoices_store.dart';

/// 這張發票是哪一筆支出：最像的前三筆與理由，都不是的話自己挑日期找。
class Candidates extends StatefulWidget {
  const Candidates({
    super.key,
    required this.store,
    required this.invoice,
    required this.busy,
    required this.onBind,
  });

  final InvoicesStore store;
  final InvoiceDetail invoice;

  /// 正在存的那一筆，沒有時是空字串。存的期間不能再選別筆。
  final String busy;
  final ValueChanged<ExpenseRef> onBind;

  @override
  State<Candidates> createState() => _CandidatesState();
}

class _CandidatesState extends State<Candidates> {
  static const _shown = 3;

  List<InvoiceMatch>? _matches;
  bool _failed = false;
  bool _finding = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final invoice = widget.invoice;
    setState(() => _failed = false);
    try {
      final reply = await widget.store.run(
        () => ApiClient.instance.transactions(
          type: 'expense',
          dateFrom: shiftDate(invoice.issueDate, -daysBefore),
          dateTo: shiftDate(invoice.issueDate, daysAfter),
          pageSize: 500,
          includeLinkedInvoice: true,
        ),
      );
      final matches = findMatches(invoice, [
        for (final row in reply.items.cast<Map>())
          Txn.fromJson(row.cast<String, dynamic>()),
      ]);
      if (mounted) setState(() => _matches = matches);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final matches = _matches ?? const [];
    final best = standsOut(matches);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Semantics(
          header: true,
          child: Text(trKey('uiInvoicesMatchTitle'), style: ApType.section),
        ),
        if (_failed)
          ApErrorState(onRetry: _load)
        else if (_matches == null)
          const ApSkeleton(child: ApBone(height: 128, radius: ApCorner.control))
        else if (matches.isEmpty)
          Text(
            trKey('uiInvoicesMatchNone'),
            style: ApType.body.copyWith(color: p.text2),
          ),
        for (final (index, match) in matches.take(_shown).indexed)
          _Match(
            match: match,
            account: widget.store.refs?.accountName(match.expense.accountId),
            best: best && index == 0,
            busy: widget.busy,
            onBind: widget.onBind,
          ),
        if (_finding)
          _FindByDate(
            store: widget.store,
            invoice: widget.invoice,
            busy: widget.busy,
            onBind: widget.onBind,
          )
        else
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ApButton.text(
              label: trKey(
                matches.isEmpty
                    ? 'uiInvoicesMatchFind'
                    : 'uiInvoicesMatchOther',
              ),
              onPressed: () => setState(() => _finding = true),
            ),
          ),
      ],
    );
  }
}

class _Match extends StatelessWidget {
  const _Match({
    required this.match,
    required this.account,
    required this.best,
    required this.busy,
    required this.onBind,
  });

  final InvoiceMatch match;
  final String? account;
  final bool best;
  final String busy;
  final ValueChanged<ExpenseRef> onBind;

  /// 為什麼覺得是這一筆。
  String get _why {
    final (expense: _, tier: _, :days, :off, :sameShop) = match;
    return [
      days == 0
          ? trKey('uiInvoicesWhySameDay')
          : trKey(days > 0 ? 'uiInvoicesWhyLater' : 'uiInvoicesWhyEarlier', {
              'count': days.abs(),
            }),
      off == 0
          ? trKey('uiInvoicesWhySameAmount')
          : trKey(off < 0 ? 'uiInvoicesWhyLess' : 'uiInvoicesWhyMore', {
              'amount': sayAmount(off.abs()),
            }),
      if (sameShop) trKey('uiInvoicesWhySameShop'),
    ].join('、');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final expense = match.expense;
    final small = ApType.sub.copyWith(color: p.text2);
    final name = expenseName(expense.note);
    final saving = busy == expense.id;
    void bind() => onBind((
      id: expense.id,
      date: expense.date,
      amount: expense.amount,
      note: expense.note,
    ));
    final press = busy.isEmpty ? bind : null;
    final label = trKey('uiInvoicesMatchBind');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: best ? p.accentSoft : p.surface,
        borderRadius: BorderRadius.circular(ApCorner.control),
        border: Border.all(
          color: best ? p.accentText : p.lineStrong,
          width: best ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (best)
                  Text(
                    trKey('uiInvoicesMatchBest'),
                    style: ApType.sub.copyWith(
                      color: p.accentText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    Text(
                      name,
                      style: ApType.row.copyWith(fontWeight: FontWeight.w600),
                    ),
                    ApMoney.flow(expense.amount, ApFlow.expense),
                  ],
                ),
                Text(
                  [
                    invoiceDay(expense.date),
                    if (account case final account? when account.isNotEmpty)
                      account,
                  ].join(' · '),
                  style: small,
                ),
                Text(_why, style: small),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (best)
            ApButton(label: label, busy: saving, onPressed: press)
          else
            ApButton.outline(label: label, busy: saving, onPressed: press),
        ],
      ),
    );
  }
}

/// 選一個日期，列出那天可以綁的支出。伺服器已經排除綁了別張發票、外幣和手續費的。
class _FindByDate extends StatefulWidget {
  const _FindByDate({
    required this.store,
    required this.invoice,
    required this.busy,
    required this.onBind,
  });

  final InvoicesStore store;
  final InvoiceDetail invoice;
  final String busy;
  final ValueChanged<ExpenseRef> onBind;

  @override
  State<_FindByDate> createState() => _FindByDateState();
}

class _FindByDateState extends State<_FindByDate> {
  late String _date = widget.invoice.issueDate;
  List<({ExpenseRef expense, String account})>? _found;
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final (date, invoice) = (_date, widget.invoice);
    setState(() => _found = _problem = null);
    List<({ExpenseRef expense, String account})>? found;
    String? problem;
    try {
      final reply = await widget.store.run(
        () => ApiClient.instance.invoiceCandidates(invoice.id, date),
      );
      found = [
        for (final row in (reply['candidates'] as List).cast<Map>())
          if (row['id'] != invoice.transactionId)
            (
              expense: (
                id: '${row['id']}',
                date: '${row['date']}',
                amount: row['amount'] as num,
                note: '${row['note'] ?? ''}',
              ),
              account: '${row['accountName'] ?? ''}',
            ),
      ];
    } catch (error) {
      problem = invoiceReason(error);
    }
    // 已經改看別天了。
    if (!mounted || date != _date) return;
    setState(() {
      _found = found;
      _problem = problem;
    });
  }

  Future<void> _pick() async {
    final day = await apPickDate(
      context,
      initial: DateTime.parse(_date),
      last: txToday(),
      today: txToday(),
    );
    if (day == null || !mounted) return;
    _date = LedgerDate.ymd(day);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final found = _found;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Divider(height: 1, color: p.line),
        PlanPick(
          label: trKey('featuresInvoicesTransactionDate'),
          value: invoiceDay(_date),
          icon: ApIcons.calendarDays,
          onTap: widget.busy.isEmpty ? _pick : null,
        ),
        if (_problem case final problem?)
          Semantics(
            liveRegion: true,
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(problem, style: ApType.body.copyWith(color: p.danger)),
                ApButton.outline(label: trKey('uiAppRetry'), onPressed: _load),
              ],
            ),
          )
        else if (found == null || found.isEmpty)
          Semantics(
            liveRegion: true,
            child: Text(
              trKey(
                found == null
                    ? 'uiInvoicesMatchLooking'
                    : 'featuresInvoicesNoExpenses',
              ),
              style: ApType.body.copyWith(color: p.text2),
            ),
          )
        else
          ApCard.rows(
            dividerInset: 16,
            rows: [
              for (final (:expense, :account) in found) _row(expense, account),
            ],
          ),
      ],
    );
  }

  Widget _row(ExpenseRef expense, String account) {
    final busy = widget.busy;
    final name = expenseName(expense.note);
    final press = busy.isEmpty ? () => widget.onBind(expense) : null;
    return ApRow(
      title: name,
      subtitle: account.isEmpty ? null : account,
      amount: ApMoney.flow(expense.amount, ApFlow.expense),
      trailing: Semantics(
        label: trKey('uiInvoicesMatchBindTo', {'name': name}),
        button: true,
        excludeSemantics: true,
        enabled: busy.isEmpty,
        onTap: press,
        child: ApButton.outline(
          label: trKey('uiInvoicesMatchBindShort'),
          busy: busy == expense.id,
          onPressed: press,
        ),
      ),
    );
  }
}
