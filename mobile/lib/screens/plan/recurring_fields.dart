import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../transactions/tx_refs.dart';
import 'plan_widgets.dart';

/// 可以選的幣別。
const planCurrencies = [
  'TWD',
  'USD',
  'JPY',
  'EUR',
  'CNY',
  'HKD',
  'GBP',
  'AUD',
  'CAD',
  'SGD',
  'KRW',
  'THB',
];

/// 固定收支表單的分類欄，帶著分類的圖示。
class RecurringCategoryPick extends StatelessWidget {
  const RecurringCategoryPick({
    super.key,
    required this.refs,
    required this.id,
    required this.type,
    required this.onTap,
    required this.missing,
  });

  final TxRefs refs;
  final String? id;

  /// expense 或 income。
  final String type;
  final VoidCallback onTap;

  /// 沒選，要標出來。
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final category = refs.category(id ?? '');
    final parent = category == null ? null : refs.parentOf(category);
    return PlanPick(
      label: trKey('dashboardTableCategory'),
      value: category == null ? null : refs.categoryPath(category.id),
      leading: category == null
          ? null
          : ApCategoryBadge(
              name: category.name,
              parent: parent?.name ?? '',
              color: (parent ?? category).color,
              kind: type,
              small: true,
            ),
      onTap: onTap,
      error: missing ? trKey('mobileLegacySelectACategory') : null,
    );
  }
}

/// 固定收支表單的帳戶欄。幣別和帳戶不同時說明用哪一種記。
class RecurringAccountPick extends StatelessWidget {
  const RecurringAccountPick({
    super.key,
    required this.account,
    required this.currency,
    required this.onTap,
    required this.missing,
  });

  final Account? account;
  final String currency;
  final VoidCallback onTap;

  /// 沒選，要標出來。
  final bool missing;

  @override
  Widget build(BuildContext context) => PlanPick(
    label: trKey('featuresCommonAccount'),
    value: account?.name,
    onTap: onTap,
    helper: switch (account) {
      final account? when account.currency != currency => trKey(
        'uiAppPlanOtherCurrency',
        {'account': account.currency, 'currency': currency},
      ),
      _ => null,
    },
    error: missing ? trKey('mobileLegacySelectAnAccount') : null,
  );
}
