import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../home/home_body.dart' show homeTime;
import '../home/home_cards.dart';
import '../ledger_title.dart';
import 'account_actions.dart';
import 'account_rows.dart';
import 'account_rules.dart';
import 'account_saver.dart' show readFailure;
import 'account_sort_menu.dart';
import 'accounts_header.dart';
import 'accounts_store.dart';

/// 頁首的「帳戶」，檢視者旁邊多一個「唯讀」。
class AccountsTitle extends StatelessWidget {
  const AccountsTitle({super.key, required this.readOnly});

  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final pushed = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    return LedgerTitle(
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            header: true,
            namesRoute: true,
            child: Text(
              trKey('uiAppAccTitle'),
              style: (pushed ? ApType.section : ApType.title).copyWith(
                color: p.text,
              ),
            ),
          ),
          if (readOnly)
            Semantics(
              label: trKey('ledgerReadOnlyNotice'),
              excludeSemantics: true,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(ApCorner.tag),
                ),
                child: Text(
                  trKey('uiAppAccReadOnly'),
                  style: ApType.sub.copyWith(color: p.text2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 總資產在上，下面依種類分組，一組一張卡。
class AccountsList extends StatefulWidget {
  const AccountsList({
    super.key,
    required this.store,
    required this.readOnly,
    required this.current,
    required this.onRefresh,
    required this.onOpen,
  });

  final AccountsStore store;
  final bool readOnly;
  final String? current;
  final Future<void> Function() onRefresh;
  final ValueChanged<Account> onOpen;

  @override
  State<AccountsList> createState() => _AccountsListState();
}

class _AccountsListState extends State<AccountsList> {
  bool _showDisabled = false;

  AccountsStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    final accounts = store.accounts;
    if (accounts == null && store.error != null && !store.loading) {
      return _scroll(context, [
        Padding(
          padding: const EdgeInsets.only(top: 72),
          child: ApErrorState(
            message: readFailure(store.error),
            onRetry: widget.onRefresh,
          ),
        ),
      ]);
    }
    return _scroll(context, [
      if (accounts != null && store.stale) ...[
        HomeStaleNotice(
          text: store.savedAt == null
              ? readFailure(store.error ?? store.worthError)
              : trKey('uiAppAccStale', {
                  'reason': readFailure(store.error ?? store.worthError),
                  'time': homeTime(store.savedAt!),
                }),
          onRetry: store.loading ? null : widget.onRefresh,
        ),
        const SizedBox(height: 12),
      ],
      // 上面已經說讀不到了，沒有總資產可以顯示時不再說一次。
      if ((accounts == null || accounts.isNotEmpty) &&
          !(store.stale && store.worth == null)) ...[
        AccountsHeader(
          store: store,
          onRates: widget.readOnly ? null : () => openRates(context, store),
          onRetry: widget.onRefresh,
        ),
        if (accounts != null && accounts.length > 1)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: AccountSortButton(store: store),
          )
        else
          const SizedBox(height: 12),
      ],
      if (accounts == null)
        ApCard(padding: EdgeInsets.zero, child: ApSkeleton.rows(count: 5))
      else if (accounts.isEmpty)
        ApEmptyState(
          title: trKey(
            widget.readOnly ? 'uiAppAccEmptyViewer' : 'uiAppAccEmpty',
          ),
          message: widget.readOnly ? null : trKey('uiAppAccEmptyHint'),
          actionLabel: widget.readOnly ? null : trKey('uiAppAccAdd'),
          onAction: widget.readOnly
              ? null
              : () => openAccountForm(context, store),
        )
      else ...[
        for (final MapEntry(key: group, value: rows) in groupAccounts(
          accounts,
          store.arrangement,
        ).entries) ...[
          _group(context, group, rows),
          const SizedBox(height: 12),
        ],
        _rates(context),
      ],
    ]);
  }

  Widget _scroll(BuildContext context, List<Widget> children) => ApRefresh(
    onRefresh: widget.onRefresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        ApScaffold.bottomPadding(context),
      ),
      children: children,
    ),
  );

  Widget _row(Account account) => AccountRow(
    key: ValueKey('account-${account.id}'),
    account: account,
    today: store.today,
    missingRates: store.missingRates,
    canWrite: !widget.readOnly,
    current: widget.current == account.id,
    onTap: () => widget.onOpen(account),
  );

  Widget _group(BuildContext context, AccountGroup group, List<Account> rows) {
    if (group == AccountGroup.disabled) return _disabled(context, rows);
    // 有欠款才能還；檢視者不能記。
    final repay =
        group == AccountGroup.card &&
        !widget.readOnly &&
        store.owing.isNotEmpty;
    return ApCard.rows(
      header: ApCardHeader(
        title: accountGroupName(group),
        // 只有一個帳戶時，小計就是那一列的數字，不用寫兩次。
        trailing: rows.length > 1 ? _subtotal(context, group, rows) : null,
        link: repay ? trKey('uiAppAccRepayShort') : null,
        onLink: repay ? () => openRepay(context, store) : null,
      ),
      rows: [for (final account in rows) _row(account)],
    );
  }

  /// 「小計 1,013,832」；信用卡是「共欠 19,689」。
  Widget _subtotal(
    BuildContext context,
    AccountGroup group,
    List<Account> rows,
  ) {
    final sum = groupTotal(rows, store.missingRates);
    final card = group == AccountGroup.card;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${trKey(card ? 'uiAppAccOwedTotal' : 'uiAppAccSubtotal')} ',
            style: ApType.sub.copyWith(color: context.ap.text2),
          ),
          TextSpan(
            text: moneyWords(card ? -sum : sum, 'TWD'),
            style: ApType.body.copyWith(
              color: context.ap.text,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  /// 停用的信用卡平常收起來，還有欠款時收起來也看得到共欠多少。
  Widget _disabled(BuildContext context, List<Account> rows) {
    final owed = -groupTotal(rows, store.missingRates);
    return ApCard.rows(
      rows: [
        Semantics(
          expanded: _showDisabled,
          child: ApRow(
            key: const ValueKey('accounts-disabled'),
            title: accountGroupName(AccountGroup.disabled),
            subtitle: [
              trKey('uiAppAccCount', {'count': rows.length}),
              if (owed > 0)
                '${trKey('uiAppAccOwedTotal')} ${moneyWords(owed, 'TWD')}',
            ].join(' · '),
            trailing: Icon(
              _showDisabled ? ApIcons.chevronUp : ApIcons.chevronDown,
              size: 18,
              color: context.ap.text2,
            ),
            onTap: () => setState(() => _showDisabled = !_showDisabled),
          ),
        ),
        if (_showDisabled)
          for (final account in rows) _row(account),
      ],
    );
  }

  Widget _rates(BuildContext context) => ApCard.rows(
    rows: [
      ApRow(
        leading: const ApIconBadge(icon: ApIcons.coins),
        title: trKey('uiAppAccRates'),
        subtitle: trKey('uiAppAccRatesHint'),
        chevron: true,
        onTap: () => openRates(context, store),
      ),
    ],
  );
}
