import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../transactions/ledger_bound.dart';
import '../transactions_screen.dart';
import 'account_form.dart';
import 'account_rules.dart';
import 'account_saver.dart';
import 'accounts_store.dart';
import 'rates_screen.dart';
import 'repay_screen.dart';

Future<T?> _push<T>(BuildContext context, Widget page, {bool dialog = false}) =>
    Navigator.of(context, rootNavigator: true).push<T>(
      MaterialPageRoute(fullscreenDialog: dialog, builder: (_) => page),
    );

/// 打開新增或編輯。存好之後，聽 [ledgerRevision] 的畫面會自己更新。
Future<void> openAccountForm(
  BuildContext context,
  AccountsStore store, [
  Account? account,
]) => _push<bool>(
  context,
  AccountFormScreen(existing: account, accounts: store.accounts ?? const []),
  dialog: true,
);

/// 記錄還款。[account] 是信用卡或付款的銀行帳戶，沒給就自己挑。
Future<void> openRepay(
  BuildContext context,
  AccountsStore store, {
  Account? account,
}) => _push<bool>(
  context,
  RepayScreen(accounts: store.accounts ?? const [], start: account),
  dialog: true,
);

Future<void> openRates(BuildContext context, AccountsStore store) =>
    _push<void>(context, RatesScreen(store: store));

Future<void> openAccountTransactions(BuildContext context, String accountId) =>
    _push<void>(
      context,
      LedgerBound(
        builder: (_, switched) =>
            TransactionsScreen(initialAccountId: switched ? null : accountId),
      ),
    );

/// 停用或重新啟用一張卡。隨時可以改回來，所以不用先問。
Future<AccountOutcome> setAccountActive(
  AccountsStore store,
  Account account,
  bool active,
) => AccountSaver(store.run).update(account, {'isActive': active});

/// 把結果說清楚。
void sayOutcome(BuildContext context, AccountOutcome outcome) {
  final (text, kind) = switch (outcome) {
    AccountSaved() => (trKey('uiAppAccChanged'), ApToastKind.success),
    AccountRefused(:final message) => (message, ApToastKind.error),
    AccountConflict() => (trKey('uiAppAccChangedElsewhere'), ApToastKind.error),
    AccountGone() => (trKey('uiAppAccGone'), ApToastKind.plain),
    AccountUnsure() => (trKey('uiAppAccUnsure'), ApToastKind.error),
  };
  apToast(context, text, kind: kind);
}

/// 刪除帳戶。有交易的帳戶伺服器不讓刪，先說明原因。回傳有沒有刪掉。
Future<bool> deleteAccount(
  BuildContext context,
  AccountsStore store,
  Account account,
) async {
  final num used;
  try {
    final detail = await store.run(
      () => ApiClient.instance.accountDetail(account.id),
    );
    used = detail['referenceCount'] as num? ?? 0;
  } catch (error) {
    if (context.mounted) {
      final gone = error is ApiException && error.statusCode == 404;
      apToast(
        context,
        gone ? trKey('uiAppAccGone') : readFailure(error),
        kind: gone ? ApToastKind.plain : ApToastKind.error,
      );
      if (gone) unawaited(store.load());
    }
    return false;
  }
  if (!context.mounted) return false;
  if (used > 0) {
    final look = await apConfirm(
      context,
      title: trKey('uiAppAccInUseTitle', {'name': account.name}),
      message: trKey(
        account.isCard ? 'uiAppAccInUseCard' : 'uiAppAccInUseOther',
        {'count': used},
      ),
      confirmLabel: trKey('uiAppAccSeeTx'),
      cancelLabel: trKey('commonClose'),
    );
    if (look && context.mounted) {
      await openAccountTransactions(context, account.id);
    }
    return false;
  }
  final cards = [
    for (final card in store.accounts ?? const <Account>[])
      if (card.isCard && card.linkedBankId == account.id) card.name,
  ];
  final sure = await apConfirm(
    context,
    title: trKey('uiAppAccDeleteAsk', {'name': account.name}),
    message: [
      trKey('uiAppAccDeleteBalance', {
        'amount': moneyWords(account.balance, account.currency),
      }),
      if (cards.isNotEmpty)
        trKey('uiAppAccDeleteCards', {'names': cards.join('、')}),
      trKey('uiAppAccDeleteNote'),
    ].join('\n'),
    confirmLabel: trKey('commonDelete'),
    danger: true,
  );
  if (!sure) return false;
  final outcome = await AccountSaver(store.run).delete(account);
  if (outcome is AccountSaved) {
    if (context.mounted) {
      apToast(context, trKey('uiAppAccDeleted', {'name': account.name}));
    }
    unawaited(store.load());
    return true;
  }
  if (context.mounted) sayOutcome(context, outcome);
  if (outcome is! AccountRefused) unawaited(store.load());
  return false;
}
