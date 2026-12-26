import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../../ui/ui.dart';
import '../accounts/account_rules.dart' show AccountFacts;
import '../add/add_saver.dart';
import '../plan/plan_save.dart' show planUncertain;
import 'invoice_models.dart';
import 'invoice_words.dart';
import 'invoices_store.dart';
import 'record_sender.dart';

/// 帳上沒有這筆支出：照發票記成新的一筆，記好就綁上。
/// 內容都先填好，通常只要看過分類和帳戶。
class RecordForm extends ChangeNotifier {
  RecordForm(this.store, this.invoice)
    : amount = TextEditingController(text: '${invoice.total}'),
      note = TextEditingController(text: invoice.sellerName),
      date = DateTime.parse(invoice.issueDate) {
    unawaited(_fill());
  }

  /// 只看最近幾筆同一家店的紀錄。
  static const _lookBack = 20;

  final InvoicesStore store;
  final InvoiceDetail invoice;
  final TextEditingController amount;
  final TextEditingController note;
  DateTime date;
  String categoryId = '';
  String _accountId = '';

  /// 分類和帳戶是照上次在這家店的紀錄填的。
  bool filled = false;
  bool _touched = false;

  bool saving = false;

  /// 帳戶和分類還沒讀到就按了存。
  bool asked = false;
  String? amountError;
  String? problem;

  /// 已經記好、只差綁上的那一筆。再試一次只綁，不會再記一筆。
  String? _booked;
  bool get booked => _booked != null;
  bool get locked => saving || booked;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  /// 能記這張發票的帳戶：台幣，而且不是停用的信用卡。
  List<Account> get accounts => [
    for (final account in store.refs?.accounts ?? const <Account>[])
      if (account.currency == 'TWD' && (!account.isCard || account.isActive))
        account,
  ];

  /// 帶進來的帳戶已經停用或是外幣時，不能默默選著。
  String get accountId =>
      accounts.any((account) => account.id == _accountId) ? _accountId : '';

  void edit({DateTime? date, String? categoryId, String? accountId}) {
    _touched = true;
    this.date = date ?? this.date;
    this.categoryId = categoryId ?? this.categoryId;
    _accountId = accountId ?? _accountId;
    amountError = null;
    _tell();
  }

  /// 上次在這家店怎麼記，就先照那樣填。已經動手改了就不要蓋掉。
  Future<void> _fill() async {
    final shop = invoice.sellerName;
    if (shop.length < 2) return;
    try {
      final reply = await store.run(
        () => ApiClient.instance.transactions(
          type: 'expense',
          keyword: shop,
          pageSize: _lookBack,
        ),
      );
      final last = [
        for (final row in reply.items.cast<Map>())
          Txn.fromJson(row.cast<String, dynamic>()),
      ].where((tx) => tx.note.contains(shop)).firstOrNull;
      if (_disposed || _touched || last == null) return;
      categoryId = last.categoryId;
      _accountId = last.accountId;
      filled = true;
      _tell();
    } catch (_) {
      // 沒有上次的紀錄可以參考，自己選就好。
    }
  }

  /// 記好並綁上之後回傳發票現在的內容。沒有做成時回傳 null，原因寫在表單上。
  Future<InvoiceDetail?> save(BuildContext page) async {
    if (saving) return null;
    final value = int.tryParse(amount.text.trim().replaceAll(',', ''));
    amountError = problem = null;
    if (!booked) {
      if (value == null || value <= 0) {
        amountError = trKey('uiInvoicesRecordAmountWrong');
      } else if (!isSameLedger(
        ApiClient.instance.activeLedgerId,
        store.ledgerId,
      )) {
        problem = trKey('uiInvoicesRecordOtherLedger');
      } else if (store.refs == null) {
        // 沒有讀到帳戶時，畫面上的「不選帳戶」不是使用者選的。
        asked = true;
        if (store.refsFailed) unawaited(store.loadRefs());
        _tell();
        return null;
      }
      if (amountError != null || problem != null) {
        _tell();
        return null;
      }
    }
    saving = true;
    _tell();
    final sender = RecordSender.of(invoice.id);
    Future<String> send() => store.run(
      () => sender.create({
        'date': LedgerDate.ymd(date),
        'type': 'expense',
        'amount': value,
        'categoryId': categoryId.isEmpty ? null : categoryId,
        'accountId': accountId.isEmpty ? null : accountId,
        'note': note.text.trim(),
        'excludeFromStats': false,
        'tagIds': const <String>[],
        'currency': 'TWD',
      }),
    );
    try {
      // 上次可能已經記好了，這時沒有網路也不能說「還沒有送出」。
      _booked ??= await (sender.unsure ? send() : sendChange(send));
    } catch (error) {
      problem = planUncertain(error)
          ? trKey('uiInvoicesRecordUnsure')
          : invoiceReason(error);
      saving = false;
      _tell();
      return null;
    }
    try {
      final next = await _bind(_booked!);
      if (page.mounted) _sayDone(page, value!);
      return next;
    } catch (error) {
      problem = trKey('uiInvoicesRecordNotBound', {
        'reason': planUncertain(error)
            ? trKey('uiTxNoConnection')
            : invoiceReason(error),
      });
      return null;
    } finally {
      saving = false;
      _tell();
    }
  }

  /// 同一天、同金額只有這一張時，伺服器在記好的當下就會自己綁上。
  Future<InvoiceDetail> _bind(String id) async {
    final now = await store.read(invoice.id);
    if (now.transactionId != id) {
      return store.write(invoice.id, {'transactionId': id});
    }
    store.take(now);
    return now;
  }

  void _sayDone(BuildContext page, int value) {
    final name = expenseName(note.text);
    final record = PostedRecord(
      id: _booked!,
      ledgerId: store.ledgerId,
      type: 'expense',
      title: name,
      amount: value,
      currency: 'TWD',
      date: LedgerDate.ymd(date),
      counted: false,
    );
    final invoiceId = invoice.id;
    apHaptic(ApHaptic.saved);
    apToast(
      page,
      trKey('uiInvoicesRecordDone', {'name': name, 'amount': sayAmount(value)}),
      onAction: () => unawaited(_undo(page, store, record, invoiceId)),
    );
  }

  static Future<void> _undo(
    BuildContext page,
    InvoicesStore store,
    PostedRecord record,
    String invoiceId,
  ) async {
    final result = await AddSaver.undo(record);
    final done = result == UndoResult.done || result == UndoResult.gone;
    if (done) {
      RecordSender.forget(invoiceId);
      // 那一張可能還開著，不能繼續寫已經綁定。
      unawaited(store.reread(invoiceId));
    }
    if (!page.mounted) return;
    apToast(
      page,
      trKey(switch (result) {
        UndoResult.done => 'uiInvoicesRecordUndone',
        UndoResult.gone => 'uiAddUndoGone',
        UndoResult.otherLedger => 'uiAddUndoOtherLedger',
        UndoResult.failed => 'uiAddUndoFailed',
      }),
      kind: done ? ApToastKind.success : ApToastKind.error,
    );
  }
}
