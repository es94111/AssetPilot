import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanPick;
import '../settings/settings_notice.dart';
import '../transactions/tx_category_picker.dart';
import '../transactions/tx_filter.dart' show txToday;
import 'invoice_words.dart';
import 'record_form.dart';

/// 「記成新的一筆」的欄位。存好的按鈕在底部，見 [RecordBar]。
class RecordNew extends StatelessWidget {
  const RecordNew(this.form, {super.key});

  final RecordForm form;

  Future<void> _date(BuildContext context) async {
    final day = await apPickDate(context, initial: form.date, today: txToday());
    if (day != null) form.edit(date: day);
  }

  Future<void> _category(BuildContext context) async {
    final picked = await txPickCategory(
      context,
      refs: form.store.refs!,
      kinds: const ['expense'],
      value: form.categoryId,
      extras: [('', trKey('uiInvoicesRecordNoCategory'))],
    );
    if (picked != null) form.edit(categoryId: picked.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([form, form.store]),
    builder: (context, _) =>
        AbsorbPointer(absorbing: form.locked, child: _fields(context)),
  );

  Widget _fields(BuildContext context) {
    final p = context.ap;
    final store = form.store;
    final refs = store.refs;
    // 還沒讀到時不能寫「先不選」，看起來會像已經決定了。
    final unread = trKey(
      store.refsFailed ? 'uiInvestFormUnread' : 'commonLoading',
    );
    final category = refs?.categoryPath(form.categoryId) ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                trKey('uiInvoicesRecordTitle'),
                style: ApType.section,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              trKey(
                form.filled ? 'uiInvoicesRecordFilled' : 'uiInvoicesRecordHint',
              ),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ],
        ),
        ApField(
          label: trKey('uiInvoicesRecordAmount'),
          controller: form.amount,
          enabled: !form.locked,
          keyboardType: TextInputType.number,
          helper: trKey('uiInvoicesRecordAmountHint'),
          error: form.amountError,
          onChanged: (_) => form.edit(),
        ),
        PlanPick(
          label: trKey('uiInvoicesRecordDate'),
          value: invoiceDay(LedgerDate.ymd(form.date)),
          icon: ApIcons.calendarDays,
          onTap: form.locked ? null : () => _date(context),
        ),
        ApField(
          label: '${trKey('uiInvoicesRecordNote')}（${trKey('uiCoreOptional')}）',
          controller: form.note,
          enabled: !form.locked,
          inputFormatters: [LengthLimitingTextInputFormatter(200)],
          onChanged: (_) => form.edit(),
        ),
        PlanPick(
          label: trKey('uiInvoicesRecordCategory'),
          value: refs == null
              ? unread
              : category.isEmpty
              ? trKey('uiInvoicesRecordNoCategory')
              : category,
          onTap: refs == null || form.locked ? null : () => _category(context),
        ),
        ApSelect<String>(
          label: trKey('uiInvoicesRecordAccount'),
          options: [
            ApOption(
              '',
              refs == null ? unread : trKey('uiInvoicesRecordNoAccount'),
            ),
            for (final account in form.accounts)
              ApOption(account.id, account.name),
          ],
          value: form.accountId,
          onChanged: refs == null || form.locked
              ? null
              : (id) => form.edit(accountId: id),
        ),
        if (refs == null && !form.booked)
          if (store.refsFailed)
            UnreadNotice(trKey('uiAddLoadFailed'), onRetry: store.loadRefs)
          else if (form.asked)
            SettingNotice(
              trKey('uiAddStillLoading'),
              kind: NoticeKind.info,
              live: true,
            ),
        if (form.problem case final problem?)
          SettingNotice(
            problem,
            kind: form.booked ? NoticeKind.warn : NoticeKind.bad,
            live: true,
          ),
      ],
    );
  }
}

/// 「記成新的一筆」底部的按鈕。
class RecordBar extends StatelessWidget {
  const RecordBar({
    super.key,
    required this.form,
    required this.onCancel,
    required this.onSave,
  });

  final RecordForm form;
  final VoidCallback onCancel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: form,
    builder: (context, _) => Row(
      spacing: 8,
      children: [
        Expanded(
          child: ApButton.outline(
            label: trKey(form.booked ? 'commonClose' : 'commonCancel'),
            onPressed: form.saving ? null : onCancel,
          ),
        ),
        Expanded(
          flex: 2,
          child: ApButton(
            label: trKey(
              form.booked
                  ? 'uiInvoicesRecordBindAgain'
                  : 'uiInvoicesRecordSave',
            ),
            busy: form.saving,
            onPressed: onSave,
          ),
        ),
      ],
    ),
  );
}
