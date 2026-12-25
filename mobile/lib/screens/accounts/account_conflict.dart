import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'account_fields.dart';
import 'account_rules.dart';
import 'account_saver.dart';

enum AccountChoice { latest, mine }

/// 別的裝置剛改過這個帳戶：並排寫出現在的內容與你改的，選一個留下。
/// 關掉面板回傳 null，什麼都不存。
Future<AccountChoice?> showAccountConflict(
  BuildContext context, {
  required Account latest,
  required Map<String, dynamic> mine,
  required List<Account> accounts,
}) => apShowSheet<AccountChoice>(
  context,
  title: trKey('uiAppAccConflictTitle'),
  builder: (context) {
    final p = context.ap;
    final currency = mine['currency'] as String? ?? latest.currency;
    String words(String field, Object? value, String currency) =>
        switch (field) {
          'category' => accountTypeName('$value'),
          'currency' => currencyName('$value'),
          'initialBalance' => moneyWords(value as num? ?? 0, currency),
          'excludeFromTotal' => trKey(
            value == true ? 'uiAppAccExcluded' : 'uiAppAccIncluded',
          ),
          'isActive' => trKey(
            value == true ? 'uiAppAccInUse' : 'uiAppAccStopped',
          ),
          'linkedBankId' =>
            accounts.where((a) => a.id == value).firstOrNull?.name ??
                trKey('uiAppAccPayFromNone'),
          'overseasFeeRate' => '${value ?? 0}%',
          'statementClosingDay' =>
            value == null
                ? trKey('uiAppAccNoClosing')
                : trKey('uiAppAccClosingDayN', {'day': value}),
          _ => '${value ?? ''}',
        };
    Widget side(String title, String text) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: ApType.tiny.copyWith(color: p.text2)),
          Text(text.isEmpty ? '—' : text, style: ApType.row),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            trKey('uiAppAccConflictHint'),
            style: ApType.body.copyWith(color: p.text2),
          ),
          for (final MapEntry(:key, :value) in mine.entries) ...[
            const SizedBox(height: 16),
            Text(
              trKey(switch (key) {
                'name' => 'uiAppAccName',
                'category' => 'uiAppAccType',
                'currency' => 'uiAppAccCurrency',
                'initialBalance' => 'uiAppAccOpening',
                'linkedBankId' => 'uiAppAccPayFrom',
                'overseasFeeRate' => 'uiAppAccFeeRate',
                'statementClosingDay' => 'uiAppAccClosingDay',
                'isActive' => 'uiAppAccActive',
                _ => 'uiAppAccInclude',
              }),
              style: ApType.sub.copyWith(
                color: p.text2,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                side(
                  trKey('uiAddConflictLatest'),
                  words(key, accountField(latest, key), latest.currency),
                ),
                const SizedBox(width: 16),
                side(trKey('uiAddConflictMine'), words(key, value, currency)),
              ],
            ),
          ],
          const SizedBox(height: 24),
          ApButton(
            label: trKey('uiAddConflictUseLatest'),
            large: true,
            onPressed: () => Navigator.pop(context, AccountChoice.latest),
          ),
          const SizedBox(height: 8),
          ApButton.outline(
            label: trKey('uiAddConflictUseMine'),
            large: true,
            onPressed: () => Navigator.pop(context, AccountChoice.mine),
          ),
        ],
      ),
    );
  },
);
