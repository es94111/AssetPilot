import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'tx_category_picker.dart';
import 'tx_filter.dart';
import 'tx_refs.dart';
import 'tx_tag_sheet.dart';

/// 一次最多處理幾筆，是伺服器的上限。
const txBatchLimit = 500;

/// 一個動作做完的結果。
enum TxOutcome {
  /// 使用者取消，或沒有東西可以改。
  none,

  /// 改好了。
  changed,

  /// 沒有改成，因為別的裝置先改過。清單要重新讀取。
  outdated,

  /// 沒收到回應，不知道有沒有改成。連得上時要重新讀取。
  unsure,
}

/// 給使用者看的錯誤。連不上時說白話，其他用伺服器給的說明。
String txErrorText(Object error) =>
    error is ApiException && error.statusCode >= 400 && error.statusCode < 500
    ? error.message
    : trKey('uiAppTxOffline');

Map<String, num> _versions(Iterable<Txn> items) => {
  for (final item in items) item.id: item.updatedAt,
};

bool _editsItself(Txn tx) => !tx.isTransfer && !tx.isFxFee;

/// 送出修改，並把結果說清楚。[done] 是成功時的提示。
///
/// 刪除時給 [removing]：沒收到回應、或伺服器說找不到時，用這筆確認帳上還在不在。
Future<TxOutcome> txSend(
  BuildContext context,
  Future<void> Function() request,
  String done, {
  List<Txn> removing = const [],
}) async {
  void say(String text, [ApToastKind kind = ApToastKind.error]) {
    if (context.mounted) apToast(context, text, kind: kind);
  }

  // 送到一半 App 換了帳本，後面的請求還是問原本那本。
  final api = ApiClient.instance;
  final ledger = api.requestLedgerId;
  try {
    await api.inLedger(ledger, request);
    say(done, ApToastKind.success);
    return TxOutcome.changed;
  } on ApiException catch (error) {
    switch (error.statusCode) {
      case 409:
        say(trKey('uiAppTxOutdated'));
        return TxOutcome.outdated;
      case 404 when removing.length == 1:
        say(trKey('uiAppTxAlreadyGone'), ApToastKind.plain);
        return TxOutcome.changed;
      case 404:
        say(trKey('uiAppTxSomeGone'));
        return TxOutcome.outdated;
      case >= 400 && < 500 && != 408:
        say(error.message);
        return TxOutcome.none;
    }
  } catch (_) {
    // 沒收到回應。伺服器可能已經做完了，下面再確認。
  }
  // 整批一起成功或失敗，問其中一筆就知道。
  if (removing.isNotEmpty) {
    switch (await api.inLedger(ledger, () => _exists(removing.first.id))) {
      case false:
        say(done, ApToastKind.success);
        return TxOutcome.changed;
      case true:
        say(trKey('uiAppTxNotDeleted'));
        return TxOutcome.outdated;
      case null:
    }
  }
  say(trKey('uiAppTxUnsure'));
  return TxOutcome.unsure;
}

/// 這筆還在不在帳上；問不到時是 null。
Future<bool?> _exists(String id) async {
  try {
    await ApiClient.instance.transactionDetail(id);
    return true;
  } on ApiException catch (error) {
    return error.statusCode == 404 ? false : null;
  } catch (_) {
    return null;
  }
}

/// 改分類。轉帳與手續費沒有自己的分類，會略過並說明。
Future<TxOutcome> txChangeCategory(
  BuildContext context,
  List<Txn> items,
  TxRefs refs,
) async {
  final usable = items.where(_editsItself).toList();
  if (usable.isEmpty) {
    apToast(context, trKey('uiAppTxNoCategoryHere'), kind: ApToastKind.plain);
    return TxOutcome.none;
  }
  List<Txn> of(String kind) => [
    for (final item in usable)
      if ((item.type == 'income') == (kind == 'income')) item,
  ];
  final kinds = [
    for (final kind in ['expense', 'income'])
      if (of(kind).isNotEmpty) kind,
  ];
  final single = items.length == 1;
  final picked = await txPickCategory(
    context,
    refs: refs,
    kinds: kinds,
    value: single ? usable.first.categoryId : '',
    kindNote: single
        ? null
        : (kind) {
            final count = of(kind).length;
            final linked = items.length - usable.length;
            final other = usable.length - count;
            return [
              trKey('uiAppTxWillChange', {'count': count}),
              if (other > 0)
                trKey(
                  kind == 'income' ? 'uiAppTxSkipExpense' : 'uiAppTxSkipIncome',
                  {'count': other},
                ),
              if (linked > 0) trKey('uiAppTxSkipLinked', {'count': linked}),
            ].join('\n');
          },
  );
  if (picked == null || !context.mounted) return TxOutcome.none;
  final chosen = of(picked.kind)
      .where((item) => item.categoryId != picked.id)
      .toList();
  if (chosen.isEmpty) return TxOutcome.none;
  final name = refs.category(picked.id)?.name ?? '';
  return txSend(
    context,
    () => ApiClient.instance.batchUpdateTransactions(_versions(chosen), {
      'categoryId': picked.id,
    }),
    single
        ? trKey('uiAppTxCategoryChanged', {'name': name})
        : trKey('uiAppTxCategoryChangedMany', {
            'count': chosen.length,
            'name': name,
          }),
  );
}

/// 改日期。轉帳兩邊一起改；手續費跟著原本那筆，不單獨改。
Future<TxOutcome> txChangeDate(BuildContext context, List<Txn> items) async {
  final usable = items.where((item) => !item.isFxFee).toList();
  if (usable.isEmpty) {
    apToast(context, trKey('uiAppTxNoDateHere'), kind: ApToastKind.plain);
    return TxOutcome.none;
  }
  final today = txToday();
  final date = await apPickDate(
    context,
    initial: DateTime.tryParse(usable.first.date) ?? today,
    today: today,
  );
  if (date == null || !context.mounted) return TxOutcome.none;
  final label = ApDateHeader.text(date, today);
  final skipped = items.length - usable.length;
  if (items.length > 1) {
    final confirmed = await apConfirm(
      context,
      title: trKey('uiAppTxMoveTitle', {
        'count': usable.length,
        'date': '${date.month}/${date.day}',
      }),
      message: [
        if (usable.any((item) => item.isTransfer)) trKey('uiAppTxMoveTransfer'),
        if (skipped > 0) trKey('uiAppTxSkipFee', {'count': skipped}),
      ].join('\n').nullIfEmpty,
      confirmLabel: trKey('uiAppTxChangeDate'),
    );
    if (!confirmed || !context.mounted) return TxOutcome.none;
  }
  return txSend(
    context,
    () => ApiClient.instance.batchUpdateTransactions(_versions(usable), {
      'date': txYmd(date),
    }),
    trKey('uiAppTxDateChanged', {'date': label.replaceAll('\u3000', ' ')}),
  );
}

/// 加上或拿掉標籤。
Future<TxOutcome> txChangeTags(BuildContext context, List<Txn> items) async {
  final usable = items.where(_editsItself).toList();
  if (usable.isEmpty) {
    apToast(context, trKey('uiAppTxNoTagsHere'), kind: ApToastKind.plain);
    return TxOutcome.none;
  }
  final skipped = items.length - usable.length;
  final change = await txPickTags(
    context,
    usable,
    note: skipped > 0 ? trKey('uiAppTxSkipLinked', {'count': skipped}) : null,
  );
  if (change == null || !context.mounted) return TxOutcome.none;
  final ids = [for (final item in usable) item.id];
  final api = ApiClient.instance;
  return txSend(context, () async {
    if (change.add.isNotEmpty) {
      await api.batchTagTransactions(ids, change.add, add: true);
    }
    if (change.remove.isNotEmpty) {
      await api.batchTagTransactions(ids, change.remove, add: false);
    }
  }, trKey('uiAppTxTagsChanged'));
}

/// 刪除。先說清楚是哪一筆、多少錢、會一起刪掉什麼，確認後才刪。
///
/// [linkedOf] 找已經載入的另一筆；找不到時再問伺服器。
Future<TxOutcome> txDelete(
  BuildContext context,
  List<Txn> items,
  TxRefs refs, {
  Txn? Function(Txn tx)? linkedOf,
}) async {
  if (items.isEmpty) return TxOutcome.none;
  final single = items.length == 1 ? items.first : null;
  Txn? linked;
  if (single != null && !single.isTransfer && single.linkedId.isNotEmpty) {
    linked = linkedOf?.call(single) ?? await txFetch(single.linkedId);
    if (!context.mounted) return TxOutcome.none;
  }
  final confirmed = await apConfirm(
    context,
    title: single == null
        ? trKey('uiAppTxDeleteMany', {'count': items.length})
        : trKey('uiAppTxDeleteOne', {'name': refs.title(single)}),
    message: single == null
        ? _describeMany(items)
        : txDescribe(single, linked, refs),
    confirmLabel: trKey('commonDelete'),
    danger: true,
  );
  if (!confirmed || !context.mounted) return TxOutcome.none;
  return txSend(
    context,
    () => ApiClient.instance.batchDeleteTransactions(_versions(items)),
    single == null
        ? trKey('uiAppTxDeletedMany', {'count': items.length})
        : trKey('mobileLegacyDeleted'),
    removing: items,
  );
}

/// 讀一筆交易；讀不到時是 null。
Future<Txn?> txFetch(String id) async {
  try {
    return Txn.fromJson(await ApiClient.instance.transactionDetail(id));
  } catch (_) {
    return null;
  }
}

/// 對話框裡的金額也跟著隱藏金額。
String _money(
  num value, {
  String currency = 'TWD',
  ApSign sign = ApSign.auto,
}) => amountsHidden.value
    ? hiddenAmount
    : formatMoney(value, currency: currency, sign: sign, symbol: true);

String _amount(Txn tx) {
  final foreign = txIsForeign(tx);
  final value = foreign ? tx.originalAmount : tx.amount;
  return _money(
    tx.isTransfer || tx.type == 'income' ? value : -value,
    currency: foreign ? tx.currency : 'TWD',
    sign: tx.type == 'income' ? ApSign.always : ApSign.auto,
  );
}

/// 刪除確認的說明：哪一天、多少錢、會一起刪掉什麼。
String txDescribe(Txn tx, Txn? linked, TxRefs refs) {
  final date = DateTime.tryParse(tx.date);
  final hasFee = !tx.isFxFee && !tx.isTransfer && tx.linkedId.isNotEmpty;
  final together = [
    if (hasFee)
      linked == null
          ? trKey('featuresTransactionsFxFee')
          : '${trKey('featuresTransactionsFxFee')} ${_amount(linked)}',
    if (tx.attachmentCount > 0)
      trKey('uiAppTxPhotos', {'count': tx.attachmentCount}),
  ];
  return [
    // 金額自己一行，字級放大時才不會從負號後面斷開。
    if (date != null)
      ApDateHeader.text(date, txToday()).replaceAll('\u3000', ' '),
    _amount(tx),
    if (tx.isTransfer) trKey('uiAppTxDeleteTransfer'),
    if (tx.isFxFee)
      linked == null
          ? trKey('uiAppTxDeleteFeeUnknown')
          : trKey('uiAppTxDeleteFee', {
              'name': refs.title(linked),
              'amount': _amount(linked),
            }),
    if (together.isNotEmpty)
      trKey('uiAppTxDeleteTogether', {'items': together.join('、')}),
    if (tx.linkedInvoice != null) trKey('uiAppTxDeleteInvoice'),
    trKey('uiAppTxDeleteFinal'),
  ].join('\n');
}

String _describeMany(List<Txn> items) {
  final ids = {for (final item in items) item.id};
  num sum(Iterable<Txn> part) => part.fold(0, (total, tx) => total + tx.amount);
  final expense = items.where((tx) => txFlow(tx) == ApFlow.expense);
  final income = items.where((tx) => tx.type == 'income');
  final transfers = items.where((tx) => tx.isTransfer);
  // 手續費和原本那筆會互相帶著刪，只有另一筆沒選到時才需要提醒。
  final fees = expense.where(
    (tx) => !tx.isFxFee && tx.linkedId.isNotEmpty && !ids.contains(tx.linkedId),
  );
  final originals = expense.where(
    (tx) => tx.isFxFee && tx.linkedId.isNotEmpty && !ids.contains(tx.linkedId),
  );
  final photos = items.fold<int>(0, (sum, tx) => sum + tx.attachmentCount);
  final together = [
    if (fees.isNotEmpty) trKey('uiAppTxFees', {'count': fees.length}),
    if (originals.isNotEmpty)
      trKey('uiAppTxOriginals', {'count': originals.length}),
    if (photos > 0) trKey('uiAppTxPhotos', {'count': photos}),
  ];
  return [
    [
      if (expense.isNotEmpty)
        trKey('uiAppTxCountExpense', {
          'count': expense.length,
          'amount': _money(-sum(expense)),
        }),
      if (income.isNotEmpty)
        trKey('uiAppTxCountIncome', {
          'count': income.length,
          'amount': _money(sum(income), sign: ApSign.always),
        }),
      if (transfers.isNotEmpty)
        trKey('uiAppTxCountTransfer', {'count': transfers.length}),
    ].join('、'),
    if (transfers.isNotEmpty) trKey('uiAppTxDeleteTransfer'),
    if (together.isNotEmpty)
      trKey('uiAppTxDeleteTogether', {'items': together.join('、')}),
    if (items.any((tx) => tx.linkedInvoice != null))
      trKey('uiAppTxDeleteInvoice'),
    trKey('uiAppTxDeleteFinal'),
  ].join('\n');
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}
