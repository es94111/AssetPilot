import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import '../home/home_cards.dart';
import '../transactions/tx_row.dart';
import '../transactions/tx_source.dart' show TxField;
import '../reconciliation/reconciliation_screen.dart';
import 'account_card_facts.dart';
import 'account_cycles.dart';
import 'account_fields.dart' show currencyName;
import 'account_rows.dart';
import 'account_rules.dart';
import 'account_sections.dart';
import 'accounts_store.dart';
import 'rate_sheet.dart' show rateText;

/// 帳戶明細的內容，順序和網頁相同：餘額、信用卡這一期、走勢、最近交易、
/// 每期帳單、帳戶資料。
class AccountDetailBody extends StatelessWidget {
  const AccountDetailBody({
    super.key,
    required this.account,
    required this.store,
    required this.data,
    required this.canWrite,
    required this.gone,
    required this.hidden,
    required this.bottomPadding,
    required this.onRefresh,
    required this.onRetry,
    required this.onOpen,
    required this.onAll,
    required this.onEdit,
    required this.onRepay,
    required this.onAccount,
    required this.onRates,
  });

  final Account account;
  final AccountsStore store;
  final AccountSections data;
  final bool canWrite, gone, hidden;
  final double bottomPadding;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;
  final ValueChanged<Txn> onOpen;
  final VoidCallback onAll, onEdit, onRates;

  /// 沒有欠款，或不能記的時候是 null，不出現。
  final VoidCallback? onRepay;

  /// 打開從這裡扣款的信用卡。
  final ValueChanged<Account> onAccount;

  static const _gap = SizedBox(height: 12);

  @override
  Widget build(BuildContext context) {
    final history = data.history.data;
    final cards = [
      for (final card in store.accounts ?? const <Account>[])
        if (card.isCard && card.linkedBankId == account.id) card,
    ];
    return ApRefresh(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPadding),
        children: [
          if (gone)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                trKey('uiAppAccGone'),
                style: ApType.body.copyWith(color: context.ap.warn),
              ),
            ),
          _Balance(
            account: account,
            noRate: account.lacksRate(store.missingRates),
            onRates: canWrite ? onRates : null,
          ),
          const SizedBox(height: 16),
          if (account.isCard) ...[
            if (account.statementClosingDay != null) ...[
              AccountCardFacts(account: account, today: store.today),
              _gap,
            ] else if (canWrite) ...[
              ApCard.rows(
                rows: [
                  ApRow(
                    leading: const ApIconBadge(icon: ApIcons.calendarDays),
                    title: trKey('uiAppAccSetClosing'),
                    subtitle: trKey('uiAppAccSetClosingHint'),
                    chevron: true,
                    onTap: onEdit,
                  ),
                ],
              ),
              _gap,
            ],
            if (onRepay != null) ...[
              ApButton(label: trKey('uiAppAccRepay'), onPressed: onRepay),
              _gap,
            ],
          ],
          if (cards.isNotEmpty) ...[_cards(cards), _gap],
          // 舊的伺服器沒有走勢，讀不到時整塊不出現。
          if (history != null) ...[_chart(context, history), _gap],
          _recent(context),
          _gap,
          if (account.isCard && account.statementClosingDay != null) ...[
            AccountCycles(
              account: account,
              today: store.today,
              cycles: data.cycles,
              onRetry: onRetry,
            ),
            _gap,
          ],
          _settings(context),
        ],
      ),
    );
  }

  /// 從這個帳戶扣款的信用卡，各欠多少，按了打開。
  Widget _cards(List<Account> cards) => ApCard.rows(
    header: ApCardHeader(title: trKey('uiAppAccCardsHere')),
    rows: [
      for (final card in cards)
        ApRow(
          leading: const AccountBadge('credit_card'),
          title: card.name,
          amount: ApMoney(card.balance.abs(), currency: card.currency),
          note: Text(debtLabel(card)),
          chevron: true,
          onTap: () => onAccount(card),
        ),
    ],
  );

  Widget _chart(BuildContext context, AccountHistory history) {
    final flip = account.isCard;
    final heading = trKey(flip ? 'uiAppAccYearDebt' : 'uiAppAccYear');
    if (!history.worthDrawing) {
      return ApCard.rows(
        header: ApCardHeader(title: heading),
        rows: [
          HomeEmptyLine(
            trKey(
              history.points.isEmpty
                  ? 'uiAppAccTrendEmpty'
                  : 'uiAppAccTrendShort',
            ),
          ),
        ],
      );
    }
    // 信用卡的餘額變少，是欠得更多。
    final more = flip ? -history.change : history.change;
    return ApCard(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: ApLine(
        dates: [for (final point in history.points) point.date],
        series: [
          ApLineSeries(
            name: trKey(flip ? 'uiAppAccOwed' : 'uiAppAccBalance'),
            values: [
              for (final point in history.points)
                flip && point.balance != 0 ? -point.balance : point.balance,
            ],
          ),
        ],
        style: ApNumberStyle.money(currency: account.currency),
        monthly: true,
        heading: heading,
        summary: trKey(
          more == 0
              ? 'uiAppAccTrendSame'
              : more > 0
              ? (flip ? 'uiAppAccTrendMoreDebt' : 'uiAppAccTrendMore')
              : (flip ? 'uiAppAccTrendLessDebt' : 'uiAppAccTrendLess'),
          {'amount': moneyWords(more.abs(), account.currency)},
        ),
        height: 140,
        hidden: hidden,
      ),
    );
  }

  Widget _recent(BuildContext context) {
    final recent = data.recent;
    final items = recent.data;
    final some = items != null && items.isNotEmpty;
    final refs = OneAccountRefs(store.refs);
    return ApCard.rows(
      header: ApCardHeader(
        title: trKey('uiAppAccRecent'),
        link: some ? trKey('uiAppAccSeeAll') : null,
        onLink: some ? onAll : null,
      ),
      rows: [
        if (some)
          for (final tx in items)
            TxRow(tx: tx, refs: refs, signed: true, onTap: () => onOpen(tx))
        else if (recent.failed)
          HomeSectionFailed(onRetry: onRetry)
        else if (recent.loading)
          ApSkeleton.rows(count: 3)
        else
          HomeEmptyLine(trKey('uiAppAccNoTx')),
      ],
    );
  }

  Widget _settings(BuildContext context) {
    final bank = store.byId(account.linkedBankId);
    final start = account.initialBalance;
    return ApCard.rows(
      header: ApCardHeader(title: trKey('uiAppAccSettings')),
      dividerInset: 16,
      rows: [
        TxField.text(
          label: trKey('uiAppAccCurrency'),
          text: currencyName(account.currency),
        ),
        if (account.isCard) ...[
          TxField.text(
            label: trKey('uiAppAccPayFrom'),
            text: bank?.name ?? trKey('uiAppAccPayFromNone'),
          ),
          TxField.text(
            label: trKey('uiAppAccClosingDay'),
            text: account.statementClosingDay == null
                ? trKey('uiAppAccPayFromNone')
                : trKey('uiAppAccClosingDayN', {
                    'day': account.statementClosingDay!,
                  }),
          ),
          TxField.text(
            label: trKey('uiAppAccFeeRate'),
            text: '${account.overseasFeeRate}%',
          ),
        ],
        TxField(
          label: trKey(
            account.isCard ? 'uiAppAccOpeningDebt' : 'uiAppAccOpening',
          ),
          child: ApMoney(
            account.isCard && start != 0 ? -start : start,
            currency: account.currency,
          ),
        ),
        TxField.text(
          label: trKey('uiAppAccTotal'),
          text: trKey(
            account.excludeFromTotal ? 'uiAppAccExcluded' : 'uiAppAccIncluded',
          ),
        ),
        ApRow(
          leading: const ApIconBadge(icon: ApIcons.scale),
          title: trKey('uiAppAccReconcile'),
          subtitle: trKey(
            canWrite ? 'uiAppAccReconcileHint' : 'uiAppAccReconcileViewer',
          ),
          chevron: true,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ReconciliationScreen(accountId: account.id),
            ),
          ),
        ),
      ],
    );
  }
}

/// 最上面的大數字，信用卡寫欠款。
class _Balance extends StatelessWidget {
  const _Balance({
    required this.account,
    required this.noRate,
    required this.onRates,
  });

  final Account account;
  final bool noRate;
  final VoidCallback? onRates;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final quiet = ApType.body.copyWith(color: p.text2);
    final rate = account.balance == 0
        ? null
        : account.twdAccumulated / account.balance;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              accountTypeName(account.category),
              if (account.isCard && !account.isActive)
                trKey('featuresAccountsCardDisabled'),
              if (account.excludeFromTotal) trKey('uiAppAccExcluded'),
            ].join(' · '),
            style: ApType.sub.copyWith(color: p.text2),
          ),
          const SizedBox(height: 10),
          Text(
            trKey(
              !account.isCard
                  ? 'uiAppAccBalance'
                  : account.balance > 0
                  ? 'uiAppAccPrepaid'
                  : 'uiAppAccOwed',
            ),
            style: quiet,
          ),
          const SizedBox(height: 2),
          ApMoney.hero(
            account.isCard ? account.balance.abs() : account.balance,
            currency: account.currency,
          ),
          if (account.isForeign)
            noRate
                ? Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        trKey('uiAppAccNoRateLong', {
                          'currency': account.currency,
                        }),
                        style: ApType.body.copyWith(color: p.warn),
                      ),
                      if (onRates != null)
                        ApButton.text(
                          label: trKey('uiAppAccSetRate'),
                          onPressed: onRates,
                        ),
                    ],
                  )
                : AboutTwd(
                    account.isCard
                        ? account.twdAccumulated.abs()
                        : account.twdAccumulated,
                    style: quiet,
                    rate: rate == null
                        ? null
                        : trKey('uiAppAccRateIs', {
                            'currency': account.currency,
                            // 匯率最多寫四位有意義的小數：31.42、0.2085。
                            'rate': rateText(
                              num.parse(rate.toStringAsFixed(rate < 1 ? 5 : 4)),
                            ),
                          }),
                  ),
        ],
      ),
    );
  }
}

/// 明細底部的動作：編輯、停用或啟用卡片、刪除。
class AccountDetailBar extends StatelessWidget {
  const AccountDetailBar({
    super.key,
    required this.busy,
    required this.active,
    required this.onEdit,
    required this.onActive,
    required this.onDelete,
  });

  final bool busy;

  /// 卡片是不是啟用中；不是信用卡時是 null，沒有停用這件事。
  final bool? active;
  final VoidCallback onEdit;
  final ValueChanged<bool> onActive;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final edit = ApButton.outline(
      icon: ApIcons.pencil,
      label: trKey('uiAppAccEdit'),
      onPressed: busy ? null : onEdit,
    );
    final toggle = active == null
        ? null
        : ApButton.outline(
            label: trKey(active! ? 'uiAppAccDisable' : 'uiAppAccEnable'),
            onPressed: busy ? null : () => onActive(!active!),
          );
    final delete = ApIconButton(
      icon: ApIcons.trash2,
      label: trKey('uiAppAccDelete'),
      color: context.ap.danger,
      onPressed: busy ? null : onDelete,
    );
    // 字很大時停用自己一列，字才不會折成兩行。
    final stacked =
        toggle != null && MediaQuery.textScalerOf(context).scale(16) >= 22;
    final row = Row(
      children: [
        Expanded(child: edit),
        if (toggle != null && !stacked) ...[
          const SizedBox(width: 8),
          Expanded(child: toggle),
        ],
        const SizedBox(width: 4),
        delete,
      ],
    );
    if (!stacked) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [toggle, const SizedBox(height: 8), row],
    );
  }
}
