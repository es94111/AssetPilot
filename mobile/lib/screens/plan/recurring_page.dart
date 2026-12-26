import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'plan_models.dart';
import 'plan_save.dart';
import 'plan_widgets.dart';
import 'plan_words.dart';
import 'recurring_form.dart';
import 'recurring_rows.dart';
import 'recurring_save.dart';
import 'recurring_sheet.dart';
import 'recurring_source.dart';

/// 固定收支：什麼時候會記、記多少，停住的怎麼處理。
class RecurringPage extends StatefulWidget {
  const RecurringPage({super.key, required this.source});

  final RecurringSource source;

  @override
  State<RecurringPage> createState() => _RecurringPageState();
}

class _RecurringPageState extends State<RecurringPage> {
  RecurringSource get _source => widget.source;

  /// 正在暫停、恢復或按了不再提示的那一筆。
  final _working = <String>{};

  bool get _readOnly => ApiClient.instance.activeLedgerReadOnly;

  /// 換帳本後還沒讀好時，畫面上仍是上一本的，這時不能補記。
  bool _current(RecurringBook book) =>
      ApiClient.instance.activeLedgerId == book.ledger;

  @override
  Widget build(BuildContext context) => PlanBody<RecurringBook>(
    source: _source,
    storage: 'plan-recurring',
    builder: (context, book, wide) {
      final hero = RecurringHero(
        book: book,
        onAdd: _readOnly || book.items.isEmpty ? null : () => _form(book),
      );
      final suggestions = book.suggestions.isEmpty
          ? null
          : RecurringSuggestions(
              book: book,
              working: _working,
              onUse: (item) => _form(book, suggestion: item),
              onDismiss: _dismiss,
            );
      if (book.items.isEmpty) {
        return [
          ApCard(
            child: ApEmptyState(
              title: trKey('uiAppPlanRecurringEmpty'),
              message: _readOnly ? null : trKey('uiAppPlanRecurringEmptyBody'),
              actionLabel: _readOnly ? null : trKey('featuresRecurringAdd'),
              onAction: () => _form(book),
            ),
          ),
          ?suggestions,
        ];
      }
      Widget? group(String title, List<Recurring> items, {Widget? action}) =>
          items.isEmpty
          ? null
          : RecurringGroup(
              title: title,
              action: action,
              book: book,
              items: items,
              working: _working,
              onOpen: (item) => _open(book, item),
              onFix: _readOnly ? null : (item) => _form(book, existing: item),
              onResume: _readOnly
                  ? null
                  : (item) => _setActive(book, item, true),
            );
      final left = [
        ?group(
          trKey('uiRecurringTrouble', {'count': book.trouble.length}),
          book.trouble,
          action: _readOnly || !book.canCatchUp || !_current(book)
              ? null
              : ApButton.outline(
                  key: const ValueKey('recurring-catch-up'),
                  label: trKey('uiRecurringCatchUp'),
                  busy: _source.catchingUp(book),
                  onPressed: () => _catchUp(book),
                ),
        ),
        ?group(trKey('uiAppPlanWithinWeek'), book.soon),
        ?group(trKey('uiAppPlanLater'), book.later),
      ];
      final right = [
        ?suggestions,
        ?group(trKey('uiAppPlanPaused'), book.paused),
        const RecurringAbout(),
      ];
      if (!wide) return [hero, ...left, ...right];
      return [
        hero,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: PlanColumn(left)),
            const SizedBox(width: 16),
            Expanded(child: PlanColumn(right)),
          ],
        ),
      ];
    },
  );

  // ── 動作 ───────────────────────────────────────────────────

  Future<void> _form(
    RecurringBook book, {
    Recurring? existing,
    RecurringSuggestion? suggestion,
  }) async {
    if (_readOnly) return;
    final message = await Navigator.of(context, rootNavigator: true)
        .push<String>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => RecurringFormScreen(
              refs: book.refs,
              existing: existing,
              suggestion: suggestion,
            ),
          ),
        );
    if (message == null || !mounted) return;
    apToast(context, message);
    await _source.load();
  }

  Future<void> _open(RecurringBook book, Recurring item) async {
    final action = await showRecurring(
      context,
      book: book,
      item: item,
      readOnly: _readOnly,
      catchingUp: _source.catchingUp(book),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case RecurringAction.catchUp:
        await _catchUp(book);
      case RecurringAction.edit:
        await _form(book, existing: item);
      case RecurringAction.toggle:
        await _setActive(book, item, !item.isActive);
      case RecurringAction.delete:
        await _delete(book, item);
    }
  }

  Future<void> _catchUp(RecurringBook book) async {
    // 補記時可能切到別的分頁，這一頁已經不在了，結果還是要說。
    final host = Navigator.of(context).context;
    String text;
    var kind = ApToastKind.error;
    try {
      final done = await _source.catchUp(book);
      if (done == null) return;
      final (:posted, :left) = done;
      final said = trKey('uiRecurringCaughtUp', {'count': posted});
      final rest = trKey('uiAppPlanCatchUpLeft', {'count': left});
      if (left > 0) {
        text = posted > 0 ? '$said。$rest' : rest;
      } else if (posted > 0) {
        (text, kind) = (said, ApToastKind.success);
      } else {
        (text, kind) = (trKey('uiRecurringNothing'), ApToastKind.plain);
      }
    } catch (error) {
      text = error is PlanUnsure
          ? trKey('uiAppPlanCatchUpUnsure')
          : planSaveError(error);
    }
    // 已經換到別本帳時不說，免得以為是眼前這一本。
    if (!host.mounted || !_current(book)) return;
    apToast(host, text, kind: kind);
  }

  Future<void> _setActive(RecurringBook book, Recurring item, bool on) async {
    if (!_working.add(item.id)) return;
    setState(() {});
    final ledger = PlanLedger();
    final name = book.name(item);
    String? problem;
    try {
      final result = await ledger.run(() => setRecurringActive(item.id, on));
      if (result == PlanSaved.gone) problem = trKey('uiAppPlanGone');
    } catch (error) {
      problem = planSaveError(error);
    }
    if (mounted) await _source.load();
    if (!mounted) return;
    setState(() => _working.remove(item.id));
    if (problem != null) {
      return apToast(context, problem, kind: ApToastKind.error);
    }
    apToast(
      context,
      trKey(on ? 'uiAppPlanResumed' : 'uiAppPlanPausedDone', {'name': name}),
    );
  }

  Future<void> _delete(RecurringBook book, Recurring item) async {
    final ledger = PlanLedger();
    final name = book.name(item);
    final sure = await apConfirm(
      context,
      title: trKey('uiAppPlanDeleteRecurring', {
        'name': name,
        'frequency': frequencyName(item.frequency),
        'amount': planMoney(originalAmount(item), currency: item.currency),
      }),
      message: trKey('uiAppPlanDeleteRecurringBody'),
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!sure || !mounted) return;
    String? problem;
    try {
      await ledger.run(() => planDelete(recurringTable, item));
    } catch (error) {
      problem = planSaveError(error);
    }
    if (!mounted) return;
    apToast(
      context,
      problem ?? trKey('uiAppPlanDeleted', {'name': name}),
      kind: problem == null ? ApToastKind.success : ApToastKind.error,
    );
    await _source.load();
  }

  Future<void> _dismiss(RecurringSuggestion item) async {
    if (!_working.add(item.signature)) return;
    setState(() {});
    final ledger = PlanLedger();
    String? problem;
    try {
      await ledger.run(
        () => ledger.api.dismissRecurringSuggestion(item.signature),
      );
    } catch (error) {
      problem = planSaveError(
        planUncertain(error) ? const PlanUnsure() : error,
      );
    }
    if (mounted) await _source.load();
    if (!mounted) return;
    setState(() => _working.remove(item.signature));
    if (problem != null) apToast(context, problem, kind: ApToastKind.error);
  }
}
