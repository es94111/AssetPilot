import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../home/home_cards.dart';
import '../home/home_data.dart';
import 'account_rules.dart';
import 'accounts_store.dart';

/// 總資產與三個組成，和首頁用同一份數字。
class AccountsHeader extends StatelessWidget {
  const AccountsHeader({
    super.key,
    required this.store,
    required this.onRates,
    required this.onRetry,
  });

  final AccountsStore store;

  /// 有幣別沒有匯率時，打開匯率。不能改的人是 null。
  final VoidCallback? onRates;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final worth = store.worth;
    if (worth == null && store.worthError != null) {
      final error = store.worthError;
      return HomeStaleNotice(
        text: trKey(
          error is ApiException && error.serverOld
              ? 'uiAppOldServerTotal'
              : 'uiAppAccNoTotal',
        ),
        onRetry: store.loading ? null : onRetry,
      );
    }
    // 文字縮進一點，和下面卡片的圓角對齊；卡片和其他卡片同寬。
    Widget inset(Widget child, {double top = 0}) =>
        Padding(padding: EdgeInsets.fromLTRB(4, top, 4, 0), child: child);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          inset(
            Text(
              trKey('uiAppAccTotal'),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ),
          const SizedBox(height: 2),
          if (worth == null)
            inset(
              const ApSkeleton(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ApBone(width: 220, height: 48, radius: 10),
                ),
              ),
            )
          else
            inset(ApMoney.hero(worth.total, live: true)),
          if (worth != null) ...[
            const SizedBox(height: 14),
            _Parts(worth: worth, inside: _inside()),
            if (_excluded() case final text?)
              inset(
                Text(text, style: ApType.sub.copyWith(color: p.text2)),
                top: 10,
              ),
            if (worthNote(worth) case final note?)
              inset(_missing(context, note)),
          ] else
            const SizedBox(height: 172),
        ],
      ),
    );
  }

  /// 「含證券帳戶 232,300」：現金與銀行的數字裡，不在下面同名那一組的錢。
  String? _inside() {
    final (:securities, :other, :prepaid) = cashElsewhere(
      store.accounts ?? const [],
      store.missingRates,
    );
    final parts = [
      for (final (name, value) in [
        ('uiAppAccInSecurities', securities),
        ('uiAppAccInOther', other),
        ('uiAppAccInPrepaid', prepaid),
      ])
        if (value != 0) trKey(name, {'amount': moneyWords(value, 'TWD')}),
    ];
    return parts.isEmpty
        ? null
        : trKey('uiAppAccInside', {'list': parts.join('、')});
  }

  /// 哪些帳戶沒有算進去。
  String? _excluded() {
    final names = [
      for (final account in store.accounts ?? const <Account>[])
        if (account.excludeFromTotal) account.name,
    ];
    if (names.isEmpty) return null;
    return trKey(
      names.length > 3 ? 'uiAppAccExcludedMany' : 'uiAppAccExcludedNames',
      {'names': names.take(3).join('、'), 'count': names.length},
    );
  }

  Widget _missing(BuildContext context, String note) {
    final p = context.ap;
    final text = Text(note, style: ApType.sub.copyWith(color: p.warn));
    if (onRates == null || store.worth!.missingRates.isEmpty) {
      return Padding(padding: const EdgeInsets.only(top: 4), child: text);
    }
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        text,
        ApButton.text(label: trKey('uiAppAccSetRate'), onPressed: onRates),
      ],
    );
  }
}

/// 手機一項一列，寬的時候並排；補充說明跟著名稱走。
class _Parts extends StatelessWidget {
  const _Parts({required this.worth, required this.inside});

  final HomeWorth worth;
  final String? inside;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final parts = [
      ('uiAppAccGroupCash', worth.cash, inside),
      (
        'uiAppAccInvest',
        worth.stocks,
        worth.stocks == 0 ? null : trKey('uiAppAccInvestHint'),
      ),
      (
        'uiAppAccDebt',
        worth.debt,
        worth.debt == 0 ? null : trKey('uiAppAccDebtHint'),
      ),
    ];
    final label = ApType.body.copyWith(color: p.text2);
    final small = ApType.sub.copyWith(color: p.text2);
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 560 ||
            MediaQuery.textScalerOf(context).scale(16) >= 22) {
          return ApCard.rows(
            dividerInset: 16,
            rows: [
              for (final (name, value, hint) in parts)
                MergeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    // 放不下時金額換到下一行。
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: [
                        Text.rich(
                          TextSpan(
                            text: trKey(name),
                            style: label,
                            children: [
                              if (hint != null)
                                TextSpan(text: '  $hint', style: small),
                            ],
                          ),
                        ),
                        ApMoney(value, style: ApType.amountRow),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Wrap(
            spacing: 40,
            runSpacing: 12,
            children: [
              for (final (name, value, hint) in parts)
                MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(trKey(name), style: label),
                      ApMoney(value, style: ApType.amountMid),
                      if (hint != null) Text(hint, style: small),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
