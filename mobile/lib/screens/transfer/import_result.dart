import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../../platform/exchange_folder.dart';
import '../../platform/file_exchange.dart';
import '../../ui/ui.dart';
import '../accounts_screen.dart';
import '../categories_screen.dart';
import '../settings/settings_parts.dart' show FootLink;
import '../stocks_screen.dart';
import '../transactions_screen.dart';
import 'import_check.dart';
import 'import_job.dart';
import 'import_modules.dart';
import 'transfer_parts.dart';

/// 一次匯入的結果。成功、略過與錯誤是三個不重疊的數字，沒有成功的可以下載回去改。
class ImportResultView extends StatefulWidget {
  const ImportResultView({
    super.key,
    required this.order,
    required this.reply,
    required this.fromLog,
  });

  final ImportOrder order;
  final ImportReply reply;
  final bool fromLog;

  @override
  State<ImportResultView> createState() => _ImportResultViewState();
}

class _ImportResultViewState extends State<ImportResultView> {
  bool _saving = false;

  Future<void> _download() async {
    if (_saving) return;
    setState(() => _saving = true);
    await _save();
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _save() async {
    final ImportOrder(:file!, :name) = widget.order;
    final text = failedCsv(file, [
      for (final (:row, :reason) in widget.reply.errors)
        if (row != null) (row: row, reason: reason),
    ], trKey('uiTransferResultReasonColumn'));
    final stem = name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    var saved = false;
    try {
      final folder = await ExchangeFolder.newPlace();
      final temp = File('${folder.path}/failed.csv');
      await temp.writeAsBytes(utf8.encode(text));
      saved = await FileExchange.instance.save(
        temp,
        name: '$stem-${trKey('uiTransferResultFailedName')}.csv',
        mime: 'text/csv',
      );
    } catch (error) {
      if (!mounted) return;
      return apToast(
        context,
        error is ApiException ? error.message : trKey('uiAppFileNotSaved'),
        kind: ApToastKind.error,
      );
    }
    if (saved && mounted) apToast(context, trKey('uiAppTransferSaved'));
  }

  (String, Widget Function()) get _place => switch (widget.order.kind) {
    TransferKind.transactions => (
      trKey('uiTransferResultSeeTransactions'),
      () => const TransactionsScreen(),
    ),
    TransferKind.accounts => (
      trKey('uiTransferResultSeeAccounts'),
      () => const AccountsScreen(),
    ),
    TransferKind.categories => (
      trKey('uiTransferResultSeeCategories'),
      () => const CategoriesScreen(),
    ),
    TransferKind.stockTransactions => (
      trKey('uiTransferResultSeeStocks'),
      () => const StocksScreen(),
    ),
    TransferKind.stockDividends => (
      trKey('uiTransferResultSeeDividends'),
      () => const StocksScreen(tab: StocksTab.dividends),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final reply = widget.reply;
    final (seeLabel, page) = _place;
    final strong = ApType.body.copyWith(fontWeight: FontWeight.w600);
    final quiet = ApType.body.copyWith(color: p.text2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        PartTitle(
          trKey('featuresDataTransferMessagesImportComplete', {
            'name': widget.order.name,
          }),
        ),
        Semantics(
          container: true,
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                trKey('featuresDataTransferImported', {
                  'count': reply.imported,
                }),
                style: strong,
              ),
              Text(
                trKey('featuresDataTransferSkipped', {'count': reply.same}),
                style: quiet,
              ),
              Text(
                trKey('featuresDataTransferErrorCount', {
                  'count': reply.failed,
                }),
                style: reply.failed > 0
                    ? strong.copyWith(color: p.danger)
                    : quiet,
              ),
            ],
          ),
        ),
        if (widget.fromLog)
          PartLines([
            trKey('uiAppTransferFromLog'),
            if (reply.failed > 0) trKey('uiAppTransferFromLogErrors'),
          ]),
        if (reply.categories.isNotEmpty)
          Text(
            trKey('featuresDataTransferCreatedCategories', {
              'items': reply.categories.join('、'),
            }),
            style: ApType.body,
          ),
        if (reply.accounts.isNotEmpty)
          Text(
            trKey('featuresDataTransferCreatedAccounts', {
              'items': reply.accounts.join('、'),
            }),
            style: ApType.body,
          ),
        if (reply.errors.isNotEmpty)
          _Issues(
            title: trKey('featuresDataTransferError'),
            items: reply.errors,
            danger: true,
          ),
        if (reply.errors.isNotEmpty && widget.order.file != null) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ApButton.outline(
              label: trKey('uiTransferResultDownload', {
                'count': reply.errors.length,
              }),
              icon: ApIcons.download,
              busy: _saving,
              onPressed: _download,
            ),
          ),
          PartLines([trKey('uiTransferResultDownloadHint')]),
        ],
        if (reply.warnings.isNotEmpty)
          _Issues(
            title: trKey('featuresDataTransferWarning'),
            items: reply.warnings,
          ),
        // 別本帳的內容，在現在這一本看不到。
        if (reply.imported > 0 &&
            isSameLedger(
              widget.order.ledgerId,
              ApiClient.instance.activeLedgerId,
            ))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ApButton.outline(
              label: seeLabel,
              onPressed: () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => page())),
            ),
          ),
      ],
    );
  }
}

/// 有問題的列，先看前五筆，按了才全部顯示。
class _Issues extends StatefulWidget {
  const _Issues({
    required this.title,
    required this.items,
    this.danger = false,
  });

  final String title;
  final List<ImportIssue> items;
  final bool danger;

  @override
  State<_Issues> createState() => _IssuesState();
}

class _IssuesState extends State<_Issues> {
  static const _first = 5;
  bool _all = false;

  String _line(ImportIssue item) => trKey('featuresDataTransferRowIssue', {
    'row': item.row ?? '?',
    'reason': item.reason.isEmpty ? widget.title : item.reason,
  });

  @override
  Widget build(BuildContext context) {
    final items = widget.items, rest = items.length - _first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          style: ApType.row.copyWith(
            color: widget.danger ? context.ap.danger : null,
          ),
        ),
        const SizedBox(height: 4),
        if (_all)
          // 最多有兩萬筆，只畫看得到的。
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: Scrollbar(
              child: ListView.builder(
                shrinkWrap: items.length < 50,
                primary: false,
                padding: const EdgeInsets.only(right: 12),
                itemCount: items.length,
                itemBuilder: (_, index) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(_line(items[index]), style: ApType.body),
                ),
              ),
            ),
          )
        else
          for (final item in items.take(_first))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(_line(item), style: ApType.body),
            ),
        if (rest > 0)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FootLink(
              label: _all
                  ? trKey('featuresDataTransferFewerIssues', {'count': _first})
                  : trKey('featuresDataTransferMoreIssues', {'count': rest}),
              onPressed: () => setState(() => _all = !_all),
            ),
          ),
      ],
    );
  }
}
