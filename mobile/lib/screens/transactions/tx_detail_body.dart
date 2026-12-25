import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'tx_actions.dart';
import 'tx_photos.dart';
import 'tx_receipt.dart';
import 'tx_refs.dart';
import 'tx_source.dart';

/// 交易明細的內容，手機整頁和平板右半邊共用。
class TxDetailBody extends StatelessWidget {
  const TxDetailBody({
    super.key,
    required this.tx,
    required this.refs,
    required this.linked,
    required this.photos,
    required this.today,
    required this.canWrite,
    required this.failed,
    required this.gone,
    required this.pane,
    required this.bottomPadding,
    required this.onRetry,
    required this.onEdit,
    required this.onCategory,
    required this.onTags,
    required this.onOpenLinked,
    required this.onPhotosChanged,
    required this.onInvoiceUnbound,
    required this.onInvoiceChanged,
    required this.onRestored,
    required this.onNoteRestored,
  });

  final Txn tx;
  final TxRefs refs;

  /// 手續費或它原本那筆。
  final Txn? linked;
  final List<String> photos;
  final DateTime today;
  final bool canWrite;
  final bool failed;
  final bool gone;
  final bool pane;
  final double bottomPadding;
  final VoidCallback onRetry;
  final VoidCallback onEdit;
  final VoidCallback onCategory;
  final VoidCallback onTags;
  final VoidCallback onOpenLinked;
  final Future<void> Function() onPhotosChanged;
  final Future<bool> Function() onInvoiceUnbound;
  final VoidCallback onInvoiceChanged;
  final void Function(Future<TxOutcome> action) onRestored;
  final void Function(Future<TxOutcome> action) onNoteRestored;

  bool get _ordinary => !tx.isTransfer && !tx.isFxFee;

  @override
  Widget build(BuildContext context) {
    final sections = [
      if (gone)
        _Notice(text: trKey('uiAppTxGone'))
      else if (failed)
        _Notice(text: trKey('uiAppTxStale'), onRetry: onRetry),
      ApCard.rows(dividerInset: 16, rows: _fields(context)),
      if (_money(context) case final rows when rows.isNotEmpty)
        ApCard.rows(dividerInset: 16, rows: rows),
      if (tx.linkedInvoice case final invoice?)
        TxReceipt(
          key: ValueKey(invoice.id),
          invoice: invoice,
          transactionId: tx.id,
          refs: refs,
          canWrite: canWrite,
          onBindingChanged: onInvoiceUnbound,
          onItemChanged: onInvoiceChanged,
        ),
      if (photos.isNotEmpty || (canWrite && _ordinary))
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Heading(trKey('featuresTransactionsPhotos')),
            TxPhotos(
              transactionId: tx.id,
              ids: photos,
              canWrite: canWrite,
              onChanged: onPhotosChanged,
            ),
          ],
        ),
      if (_source(context) case final rows when rows.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Heading(trKey('uiAppTxSource')),
            ApCard.rows(dividerInset: 16, rows: rows),
          ],
        ),
    ];
    return ListView(
      // 右半邊不能搶走 iPhone 點狀態列回頂端的功能，那是給清單用的。
      primary: pane ? false : null,
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPadding),
      children: [
        _header(context),
        for (final section in sections) ...[
          section,
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  Widget _header(BuildContext context) {
    final p = context.ap;
    final date = DateTime.tryParse(tx.date);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 這裡要看得到完整的金額，放不下時只縮小，不改寫成「萬」。
          FittedBox(
            fit: BoxFit.scaleDown,
            child: TxAmount(
              tx,
              style: pane ? ApType.amountLarge : ApType.heroMobile,
            ),
          ),
          if (txIsForeign(tx))
            DefaultTextStyle.merge(
              style: ApType.body.copyWith(color: p.text2),
              child: TxAbout(tx.amount),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              TxBadge(tx, refs),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(refs.title(tx), style: ApType.section),
                    ),
                    if (date != null)
                      Text(
                        ApDateHeader.text(date, today),
                        style: ApType.body.copyWith(color: p.text2),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _fields(BuildContext context) {
    final p = context.ap;
    final unknown = trKey('uiAppTxUnknownAccount');
    String account(String name) => name.isEmpty ? unknown : name;
    final hint = ApType.row.copyWith(
      color: p.text3,
      fontWeight: FontWeight.w400,
    );
    final path = refs.categoryPath(tx.categoryId);
    return [
      if (tx.isTransfer) ...[
        TxField.text(
          label: trKey('uiAppTxFrom'),
          text: refs.transferSides(tx).from,
        ),
        TxField.text(
          label: trKey('uiAppTxTo'),
          text: refs.transferSides(tx).to,
        ),
      ] else ...[
        if (!tx.isFxFee)
          TxField.text(
            label: trKey('dashboardTableCategory'),
            text: path.isEmpty ? refs.categoryLeaf(tx) : path,
            onTap: canWrite ? onCategory : null,
          ),
        TxField.text(
          label: trKey('featuresCommonAccount'),
          text: account(refs.accountName(tx.accountId)),
        ),
      ],
      if (tx.isFxFee && linked != null)
        TxField(
          label: trKey('uiAppTxOriginal'),
          onTap: onOpenLinked,
          child: Text(refs.title(linked!)),
        ),
      if (_ordinary && (canWrite || tx.tags.isNotEmpty))
        TxField(
          label: trKey('uiAppTxTags'),
          onTap: canWrite ? onTags : null,
          child: tx.tags.isEmpty
              ? Text(trKey('uiAppTxAddTag'), style: hint)
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final tag in tx.tags) _Tag(tag.name)],
                ),
        ),
      // 備註通常就是上面的店名，不重複寫一次。
      if (_ordinary && canWrite && tx.note.trim().isEmpty)
        TxField(
          label: trKey('featuresCommonNote'),
          onTap: onEdit,
          child: Text(trKey('uiAppTxAddNote'), style: hint),
        )
      else if (tx.isTransfer && tx.note.trim().isNotEmpty)
        TxField.text(label: trKey('featuresCommonNote'), text: tx.note.trim()),
      if (tx.excludeFromStats && !tx.isTransfer)
        TxField.text(
          label: trKey('uiAppTxStats'),
          text: trKey('featuresCommonExcludeFromStats'),
        ),
      if (tx.isTransfer && canWrite)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Text(
            trKey('uiAppTxTransferHint'),
            style: ApType.sub.copyWith(color: p.text3),
          ),
        ),
    ];
  }

  /// 外幣、匯率與手續費。
  List<Widget> _money(BuildContext context) {
    final fee = tx.isFxFee || tx.isTransfer ? null : linked;
    final feeAmount = fee?.amount ?? (tx.isFxFee ? 0 : tx.fxFee);
    final foreign = txIsForeign(tx);
    final rate = num.tryParse(tx.fxRate) ?? 1;
    return [
      if (foreign && rate > 0 && rate != 1)
        TxField.text(
          label: trKey('uiAppTxRate'),
          text: '1 ${tx.currency} = ${tx.fxRate} TWD',
        ),
      if (foreign && feeAmount > 0)
        TxField(
          label: trKey('uiAppTxInTwd'),
          child: ApMoney(tx.amount, symbol: true),
        ),
      if (feeAmount > 0)
        TxField(
          label: trKey('uiAppTxFee'),
          onTap: fee == null ? null : onOpenLinked,
          child: ApMoney(feeAmount, symbol: true),
        ),
      if (feeAmount > 0)
        TxField(
          label: trKey('uiAppTxWithFee'),
          child: ApMoney(
            tx.amount + feeAmount,
            symbol: true,
            style: ApType.amountRow,
          ),
        ),
    ];
  }

  List<Widget> _source(BuildContext context) {
    final readOnly = !canWrite;
    final scheduled = DateTime.tryParse(tx.scheduledDate);
    return [
      if (tx.sourceRecurringName.isNotEmpty)
        TxField.text(
          label: trKey('navRecurring'),
          text: scheduled == null
              ? tx.sourceRecurringName
              : '${tx.sourceRecurringName}（${trKey('uiAppTxScheduled', {'date': '${scheduled.month}/${scheduled.day}'})}）',
        ),
      if (tx.aiCreated)
        TxField.text(
          label: trKey('uiAppTxAi'),
          text: trKey('uiAppTxAiMade'),
          trailing: readOnly
              ? null
              : ApButton.danger(
                  label: trKey('uiAppTxDeleteThis'),
                  onPressed: () =>
                      onRestored(txRestoreCreated(context, tx, refs, linked)),
                ),
        ),
      if (tx.noteAiModified)
        TxField.text(
          label: trKey('uiAppTxAi'),
          text: trKey('uiAppTxAiNote'),
          trailing: readOnly
              ? null
              : ApButton.text(
                  label: trKey('featuresTransactionsRestoreNote'),
                  onPressed: () => onNoteRestored(txRestoreNote(context, tx)),
                ),
        ),
      if (tx.repaymentSummaryId.isNotEmpty)
        TxField.text(
          label: trKey('uiAppTxRepayment'),
          text: trKey('featuresTransactionsViewRepaymentAllocation'),
          onTap: () => txShowRepayment(context, tx.repaymentSummaryId),
        ),
      if (tx.createdAt case final DateTime at)
        TxField.text(
          label: trKey('uiAppTxCreatedAt'),
          text: txTimeLabel(LedgerClock.at(at), today),
        ),
    ];
  }
}

/// 明細底部的動作：編輯、再記一筆、刪除。
class TxDetailBar extends StatelessWidget {
  const TxDetailBar({
    super.key,
    required this.tx,
    required this.onEdit,
    required this.onChangeDate,
    required this.onOriginal,
    required this.onAgain,
    required this.onDelete,
  });

  final Txn tx;
  final VoidCallback onEdit;
  final VoidCallback onChangeDate;
  final VoidCallback? onOriginal;
  final VoidCallback onAgain;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: tx.isFxFee
            ? ApButton.outline(
                label: trKey('uiAppTxSeeOriginal'),
                onPressed: onOriginal,
              )
            : tx.isTransfer
            ? ApButton.outline(
                icon: ApIcons.calendarDays,
                label: trKey('uiAppTxChangeDate'),
                onPressed: onChangeDate,
              )
            : ApButton.outline(
                icon: ApIcons.pencil,
                label: trKey('uiAppTxEdit'),
                onPressed: onEdit,
              ),
      ),
      if (!tx.isFxFee) ...[
        const SizedBox(width: 8),
        Expanded(
          child: ApButton.outline(
            icon: ApIcons.copy,
            label: trKey('uiAppTxAgain'),
            onPressed: onAgain,
          ),
        ),
      ],
      const SizedBox(width: 4),
      ApIconButton(
        icon: ApIcons.trash2,
        label: trKey('commonDelete'),
        color: context.ap.danger,
        onPressed: onDelete,
      ),
    ],
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: context.ap.surface2,
      borderRadius: BorderRadius.circular(ApCorner.tag),
    ),
    child: Text(name, style: ApType.body.copyWith(color: context.ap.text)),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: ApType.body.copyWith(
          color: context.ap.text2,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: context.ap.surface2,
        borderRadius: BorderRadius.circular(ApCorner.control),
      ),
      child: Row(
        children: [
          Expanded(child: Text(text, style: ApType.body)),
          if (onRetry != null)
            ApButton.text(label: trKey('uiAppRetry'), onPressed: onRetry),
        ],
      ),
    ),
  );
}
