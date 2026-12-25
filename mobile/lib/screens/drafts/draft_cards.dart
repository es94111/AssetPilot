import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../transactions/tx_filter.dart';
import '../transactions/tx_source.dart';
import 'draft_info.dart';

Widget _badge(DraftInfo info) {
  final category = info.refs.category(info.field('categoryId'));
  if (!info.transfer && category != null) {
    return ApCategoryBadge(
      name: category.name,
      parent: info.refs.parentOf(category)?.name ?? '',
      color: category.color,
      kind: info.flow == ApFlow.income ? 'income' : 'expense',
    );
  }
  return ApIconBadge(
    icon: switch (info.flow) {
      ApFlow.transfer => ApIcons.arrowLeftRight,
      ApFlow.income => ApIcons.banknote,
      ApFlow.expense => ApIcons.receiptText,
    },
  );
}

Widget? _amount(DraftInfo info) => switch (info.amount) {
  final num amount => ApMoney.flow(amount, info.flow, currency: info.currency),
  null => null,
};

/// 等著送出的一筆。點下去看全部內容，再決定送出、修改或刪除。
class DraftRow extends StatelessWidget {
  const DraftRow({
    super.key,
    required this.info,
    required this.sending,
    required this.onTap,
  });

  final DraftInfo info;
  final bool sending;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ApRow(
    leading: _badge(info),
    title: info.title,
    subtitle: [
      info.subtitle,
      if (sending)
        trKey('uiShellUnsentTrying')
      else if (info.reason case final reason?)
        trKey('uiAppDraftLast', {'reason': reason}),
    ].join('\n'),
    amount: _amount(info),
    chevron: true,
    onTap: onTap,
  );
}

/// 要處理的一筆：沒有送成功的，或已經入帳只差照片的。原因和按鈕直接看得到。
class DraftCard extends StatelessWidget {
  const DraftCard({
    super.key,
    required this.info,
    required this.sending,
    required this.busy,
    required this.canSend,
    required this.onSend,
    required this.onEdit,
    required this.onDelete,
  });

  final DraftInfo info;
  final bool sending;
  final bool busy;

  /// 唯讀的帳本只能刪除。
  final bool canSend;
  final VoidCallback onSend;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return ApCard(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApRow(
            leading: _badge(info),
            title: info.title,
            subtitle: info.subtitle,
            amount: _amount(info),
          ),
          if (info.reason case final reason?)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.warnSoft,
                borderRadius: BorderRadius.circular(ApCorner.control),
              ),
              child: Text(reason, style: ApType.body.copyWith(color: p.text)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
            child: Row(
              children: [
                // 刪除和送出分在兩邊，才不會按錯。
                _DeleteButton(
                  label: trKey(
                    info.posted ? 'uiAppTxDraftDiscard' : 'commonDelete',
                  ),
                  onPressed: busy ? null : onDelete,
                ),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 4,
                    children: [
                      if (canSend && info.posted)
                        ApButton.outline(
                          label: trKey('uiAppTxDraftSendPhotos'),
                          busy: sending,
                          onPressed: busy ? null : onSend,
                        )
                      else if (canSend) ...[
                        if (!info.needsChoice)
                          ApButton.text(
                            label: trKey('uiAppRetry'),
                            busy: sending,
                            onPressed: busy ? null : onSend,
                          ),
                        ApButton.outline(
                          label: trKey('uiAppDraftFix'),
                          onPressed: busy ? null : onEdit,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 只有紅字的刪除，不搶走旁邊的主要動作。
class _DeleteButton extends StatelessWidget {
  const _DeleteButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: context.ap.danger,
      minimumSize: const Size(ApLayout.touch, ApLayout.touch),
      padding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    child: Text(label, style: ApType.row),
  );
}

/// 在面板裡選了什麼。
enum DraftChoice { send, edit, delete, move, switchLedger }

/// 一筆草稿的全部內容。[elsewhere] 是別本帳的草稿能做的事：改記到個人帳本，
/// 或切到那本帳。不能送出也沒有它時，只能刪除。
Future<DraftChoice?> showDraft(
  BuildContext context,
  DraftInfo info, {
  required bool canSend,
  DraftChoice? elsewhere,
}) => apShowSheet<DraftChoice>(
  context,
  title: info.title,
  builder: (context) {
    void choose(DraftChoice choice) => Navigator.pop(context, choice);
    final rows = [
      (trKey('dashboardTableDate'), info.date),
      (trKey('featuresCommonAccount'), info.account),
      if (!info.transfer) (trKey('dashboardTableCategory'), info.category),
      (
        trKey('uiAddPhotos'),
        info.photos == 0
            ? ''
            : trKey('uiAppDraftPhotos', {'count': info.photos}),
      ),
      (
        trKey('uiAppDraftSavedAt'),
        txTimeLabel(info.draft.createdAt.toLocal(), txToday()),
      ),
    ];
    final p = context.ap;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(info.kind, style: ApType.row)),
              if (info.amount case final amount?)
                ApMoney.flow(
                  amount,
                  info.flow,
                  currency: info.currency,
                  style: ApType.amountLarge,
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final (name, value) in rows)
            if (value.isNotEmpty)
              MergeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: ApType.body.copyWith(color: p.text2)),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          value,
                          textAlign: TextAlign.end,
                          style: ApType.body,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          if (info.reason case final reason?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                trKey('uiAppDraftLast', {'reason': reason}),
                style: ApType.body.copyWith(color: p.warn),
              ),
            ),
          const SizedBox(height: 16),
          if (canSend) ...[
            ApButton(
              label: trKey('uiAppTxDraftSend'),
              icon: ApIcons.send,
              large: true,
              onPressed: () => choose(DraftChoice.send),
            ),
            const SizedBox(height: 8),
          ],
          if (elsewhere != null) ...[
            ApButton(
              label: trKey(
                elsewhere == DraftChoice.move
                    ? 'uiAppDraftMove'
                    : 'uiAppDraftSwitch',
              ),
              large: true,
              onPressed: () => choose(elsewhere),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: ApButton.danger(
                  label: trKey('commonDelete'),
                  onPressed: () => choose(DraftChoice.delete),
                ),
              ),
              if (canSend) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: ApButton.outline(
                    label: trKey('uiAppDraftChange'),
                    onPressed: () => choose(DraftChoice.edit),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  },
);
