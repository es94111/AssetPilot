import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'add_form.dart';

enum EditChoice { latest, mine }

/// 編輯的這筆別的裝置剛改過：並排寫出現在的內容與你改的，選一個留下。
/// 關掉面板回傳 null，什麼都不存。
Future<EditChoice?> showEditConflict(
  BuildContext context,
  AddForm form,
  Txn latest,
) => apShowSheet<EditChoice>(
  context,
  title: trKey('uiAddConflictTitle'),
  builder: (context) {
    final p = context.ap;
    String text(num amount, String currency) => amountsHidden.value
        ? hiddenAmount
        : formatMoney(amount, currency: currency);
    final rows = [
      (
        'dashboardTableAmount',
        text(latest.originalAmount, latest.currency),
        text(form.result.value, form.currency),
      ),
      (
        'dashboardTableCategory',
        form.categoryById(latest.categoryId)?.name ?? '',
        form.category?.name ?? '',
      ),
      (
        'featuresCommonAccount',
        form.accountById(latest.accountId)?.name ?? '',
        form.account?.name ?? '',
      ),
      ('dashboardTableDate', latest.date, form.body()['date'] as String),
      ('featuresCommonNote', latest.note, form.note),
    ];
    Widget column(String title, String Function((String, String, String)) of) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: ApType.sub.copyWith(
                  color: p.text2,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final row in rows)
                if (row.$2 != row.$3 || row == rows.first)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trKey(row.$1),
                          style: ApType.tiny.copyWith(color: p.text2),
                        ),
                        Text(
                          of(row).isEmpty ? '—' : of(row),
                          style: ApType.row,
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            trKey('uiAddConflictHint'),
            style: ApType.body.copyWith(color: p.text2),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              column(trKey('uiAddConflictLatest'), (row) => row.$2),
              const SizedBox(width: 16),
              column(trKey('uiAddConflictMine'), (row) => row.$3),
            ],
          ),
          const SizedBox(height: 24),
          ApButton(
            label: trKey('uiAddConflictUseLatest'),
            large: true,
            onPressed: () => Navigator.pop(context, EditChoice.latest),
          ),
          const SizedBox(height: 8),
          ApButton.outline(
            label: trKey('uiAddConflictUseMine'),
            large: true,
            onPressed: () => Navigator.pop(context, EditChoice.mine),
          ),
        ],
      ),
    );
  },
);
