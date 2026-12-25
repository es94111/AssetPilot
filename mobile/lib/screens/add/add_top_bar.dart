import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart';
import 'add_form.dart';

/// 最上面一列。新增時是三選一加「連續」；編輯與通知草稿是標題，底色也不同。
class AddTopBar extends StatelessWidget {
  const AddTopBar({
    super.key,
    required this.form,
    required this.continuous,
    required this.onClose,
    required this.onContinuous,
    required this.onDelete,
    required this.onKeepEdits,
  });

  final AddForm form;
  final bool continuous;
  final VoidCallback? onClose;
  final VoidCallback onContinuous;
  final VoidCallback? onDelete;
  final VoidCallback? onKeepEdits;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final bar = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            ApIconButton(
              icon: ApIcons.x,
              label: trKey('commonClose'),
              onPressed: onClose,
            ),
            Expanded(
              child: form.mode == AddMode.create
                  ? Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.6,
                          child: ApSegmented<String>(
                            options: [
                              ('expense', trKey('dashboardOverviewExpense')),
                              ('income', trKey('dashboardOverviewIncome')),
                              (
                                'transfer',
                                trKey('featuresTransactionsTransfer'),
                              ),
                            ],
                            value: form.type,
                            onChanged: form.setType,
                          ),
                        ),
                      ),
                    )
                  : _title(p),
            ),
            ...switch (form.mode) {
              AddMode.create => [_repeat(p)],
              AddMode.edit => [
                if (onDelete != null)
                  ApIconButton(
                    icon: ApIcons.trash2,
                    label: trKey('mobileLegacyDeleteTransaction'),
                    color: p.danger,
                    onPressed: onDelete,
                  ),
              ],
              AddMode.notification => [
                ApIconButton(
                  icon: ApIcons.save,
                  label: trKey('notificationCaptureSaveDraft'),
                  onPressed: onKeepEdits,
                ),
              ],
            },
          ],
        ),
      ),
    );
    // 記到共用帳本時一定寫出來，不管是從哪裡打開的。
    if (form.pin.personal || form.isEdit) return bar;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        bar,
        LedgerName(
          ledgerId: form.pin.ledgerId,
          builder: (context, name) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: Text(
              key: const ValueKey('add-ledger'),
              trKey('uiAppAddToLedger', {
                'name': name ?? trKey('uiAppLedgerShared'),
              }),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: ApType.sub.copyWith(
                color: p.text2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _title(ApPalette p) => Semantics(
    header: true,
    namesRoute: true,
    child: Row(
      children: [
        if (form.isEdit) ...[
          Icon(ApIcons.pencil, size: 18, color: p.accentText),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            trKey(switch ((form.mode, form.type)) {
              (AddMode.notification, _) => 'notificationCaptureReviewTitle',
              (_, 'income') => 'uiAddEditIncome',
              (_, 'transfer') => 'uiAddEditTransfer',
              _ => 'uiAddEditExpense',
            }),
            style: ApType.section.copyWith(
              color: form.isEdit ? p.accentText : p.text,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _repeat(ApPalette p) => MergeSemantics(
    child: Semantics(
      toggled: continuous,
      child: IconButton(
        key: const ValueKey('add-continuous'),
        tooltip: trKey('uiAddContinuous'),
        onPressed: onContinuous,
        style: IconButton.styleFrom(
          backgroundColor: continuous ? p.accentSoft : null,
          foregroundColor: continuous ? p.accentText : p.text,
        ),
        icon: const Icon(ApIcons.repeat, size: 22),
      ),
    ),
  );
}
