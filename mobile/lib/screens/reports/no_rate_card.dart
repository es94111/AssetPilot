import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../accounts/account_actions.dart' show openRates;
import '../accounts/accounts_store.dart';

/// 伺服器說沒有這種幣別的匯率，算不出來。
bool rateMissing(Object? error) => switch (error) {
  ApiException(code: 'RateUnavailable') => true,
  _ => false,
};

/// 沒有匯率：說清楚資料沒事，再給兩條路。設定好匯率後，報表會自己重讀。
class NoRateCard extends StatelessWidget {
  const NoRateCard({super.key, required this.currency, required this.onTwd});

  final String currency;

  /// 改用台幣看。
  final VoidCallback onTwd;

  Future<void> _setRate(BuildContext context) async {
    final store = AccountsStore();
    unawaited(store.load());
    await openRates(context, store);
    store.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final able = !ApiClient.instance.activeLedgerReadOnly;
    return ApCard(
      child: ApEmptyState(
        title: trKey('uiReportsNoRateTitle', {'currency': currency}),
        message: trKey(able ? 'uiReportsNoRateHint' : 'uiReportsNoRateViewer'),
        action: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            ApButton.outline(
              label: trKey('uiReportsNoRateUseTwd'),
              onPressed: onTwd,
            ),
            if (able)
              ApButton.outline(
                label: trKey('uiReportsNoRateSetRate'),
                onPressed: () => unawaited(_setRate(context)),
              ),
          ],
        ),
      ),
    );
  }
}
