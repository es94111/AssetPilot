import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'add_form.dart';

/// 轉帳：轉出、轉入、對調，和轉出後的餘額。
class TransferPanel extends StatelessWidget {
  const TransferPanel({
    super.key,
    required this.form,
    required this.onFrom,
    required this.onTo,
  });

  final AddForm form;
  final VoidCallback onFrom;
  final VoidCallback onTo;

  String? get _problem => switch (form.problem) {
    AddProblem.account => trKey('uiAddNeedFrom'),
    AddProblem.toAccount => trKey('uiAddNeedTo'),
    AddProblem.sameAccount => trKey(
      'mobileLegacyTheSourceAndDestinationAccountsMustDiffer',
    ),
    AddProblem.crossCurrency => trKey('uiAddCrossCurrency'),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final problem = _problem;
    final incoming = form.existing?.type == 'transfer_in';
    // 編輯轉入的那一筆時，帳戶欄位存的是轉入帳戶。
    final from = incoming ? form.toAccount : form.account;
    final to = incoming ? form.account : form.toAccount;
    final locked = form.accountsLocked;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            alignment: AlignmentDirectional.centerEnd,
            children: [
              ApCard.rows(
                dividerInset: 16,
                rows: [
                  _side(
                    context,
                    const ValueKey('add-from'),
                    trKey('uiAddFrom'),
                    from,
                    locked ? null : onFrom,
                  ),
                  _side(
                    context,
                    const ValueKey('add-to'),
                    trKey('uiAddTo'),
                    to,
                    locked ? null : onTo,
                  ),
                ],
              ),
              if (!locked)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: Material(
                    color: p.raised,
                    shape: CircleBorder(side: BorderSide(color: p.lineStrong)),
                    child: ApIconButton(
                      icon: ApIcons.arrowUpDown,
                      label: trKey('uiAddSwap'),
                      onPressed: form.swapAccounts,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (problem != null)
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Icon(ApIcons.circleAlert, size: 18, color: p.danger),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      problem,
                      style: ApType.body.copyWith(color: p.danger),
                    ),
                  ),
                ],
              ),
            )
          else if (locked)
            Text(
              trKey('uiAddTransferLocked'),
              style: ApType.sub.copyWith(color: p.text2),
            )
          else if (from != null)
            _after(context, from),
        ],
      ),
    );
  }

  Widget _side(
    BuildContext context,
    Key key,
    String label,
    Account? account,
    VoidCallback? onTap,
  ) {
    final p = context.ap;
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: ApLayout.rowPhone),
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 72, 8),
            child: Row(
              children: [
                Text(label, style: ApType.body.copyWith(color: p.text2)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account?.name ?? trKey('uiAddPickAccount'),
                        style: ApType.row.copyWith(
                          color: account == null ? p.accentText : p.text,
                        ),
                      ),
                      if (account != null)
                        ApMoney(
                          account.balance,
                          currency: account.currency,
                          style: ApType.sub,
                          color: p.text2,
                          fit: true,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _after(BuildContext context, Account from) {
    final p = context.ap;
    final amount = form.result;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Text(
          trKey('uiAddAfter', {'name': from.name}),
          style: ApType.body.copyWith(color: p.text2),
        ),
        ApMoney(
          from.balance - (amount.ok ? amount.value : 0),
          currency: from.currency,
          style: ApType.amountRow,
        ),
      ],
    );
  }
}
