import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import 'add_form.dart';
import 'add_saver.dart';

/// `咖啡 120`。隱藏金額時只有名稱。
String recordText(PostedRecord record) => amountsHidden.value
    ? record.title
    : '${record.title} ${formatMoney(record.amount, currency: record.currency)}';

/// `已記 咖啡 120・今天共 386`。
///
/// [today] 是包含這一筆的今天支出；不是今天、不計入統計或不知道時就不寫。
String savedText(PostedRecord record, {required bool edit, num? today}) {
  final saved = trKey(edit ? 'uiAddEdited' : 'uiAddSaved', {
    'item': recordText(record),
  });
  final counts =
      !edit && today != null && !amountsHidden.value && countsToday(record);
  return counts
      ? '$saved・${trKey('uiAddTodayTotal', {'amount': formatMoney(today)})}'
      : saved;
}

/// 上次沒存的內容寫成一句：`咖啡 120`，沒有金額時用備註。
String unfinishedText(Map<String, dynamic> draft) {
  final form = AddForm()..restore({...draft, 'date': null});
  final text = [
    if (draft['categoryName'] case final String name) name,
    if (form.amount.isNotEmpty && !amountsHidden.value)
      formatMoney(form.result.value, currency: form.currency),
    if (form.amount.isEmpty && form.note.isNotEmpty) form.note,
  ].join(' ');
  form.dispose();
  return text;
}

bool countsToday(PostedRecord record) =>
    record.type == 'expense' &&
    record.counted &&
    record.date == LedgerDate.ymd(LedgerClock.today());

/// 復原以後要說的話，[done] 是帳上已經沒有這一筆。
({String text, bool done}) undoText(UndoResult result, PostedRecord record) =>
    switch (result) {
      UndoResult.done => (
        text: trKey('uiAddUndone', {'item': recordText(record)}),
        done: true,
      ),
      UndoResult.gone => (text: trKey('uiAddUndoGone'), done: true),
      UndoResult.otherLedger => (
        text: trKey('uiAddUndoOtherLedger'),
        done: false,
      ),
      UndoResult.failed => (text: trKey('uiAddUndoFailed'), done: false),
    };

/// 畫面已經關掉以後復原，成功才說已復原。原本的頁面由 `ApiClient` 通知重新讀取。
Future<void> undoAfterClosing(
  NavigatorState navigator,
  PostedRecord record,
) async {
  final (:text, :done) = undoText(await AddSaver.undo(record), record);
  if (!navigator.mounted) return;
  apToast(
    navigator.context,
    text,
    kind: done ? ApToastKind.success : ApToastKind.error,
  );
}

/// 連續記帳時，這次一共記了幾筆、多少錢。
class AddTally {
  int count = 0;
  int drafts = 0;

  /// 支出減收入的台幣合計。有一筆不知道約當台幣時是 null，就不寫合計。
  num? _sum = 0;

  bool get isEmpty => count + drafts <= 0;

  void add(PostedRecord record) => _change(record, 1);
  void remove(PostedRecord record) => _change(record, -1);

  void _change(PostedRecord record, int by) {
    count += by;
    if (record.type == 'transfer') return;
    final (sum, twd) = (_sum, record.twd);
    _sum = sum == null || twd == null
        ? null
        : sum + (record.type == 'income' ? -twd : twd) * by;
  }

  /// `已記 3 筆・540`。
  String get text {
    if (isEmpty) return trKey('uiAddContinuousOn');
    final sum = _sum;
    return [
      trKey('uiAddTally', {'count': count}),
      if (sum != null && sum > 0 && !amountsHidden.value) formatMoney(sum),
      if (drafts > 0) trKey('uiAddTallyDrafts', {'count': drafts}),
    ].join('・');
  }
}
