import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/settings_parts.dart' show NoticeKind, SettingNotice;
import 'import_check.dart';
import 'import_draft.dart';
import 'import_mapping.dart';
import 'import_modules.dart';
import 'transfer_parts.dart';

const _shown = 5;

/// 沒有名字的欄寫成「第 5 欄」。
String columnLabel(String name) => RegExp(r'^#\d+$').hasMatch(name)
    ? trKey('uiReconcileFormatNth', {'number': name.substring(1)})
    : name;

/// 檔案裡的一格。金額跟著「隱藏金額」。
String cellText(FieldRule field, String text) =>
    text.isNotEmpty && field.money && amountsHidden.value ? hiddenAmount : text;

String _names(List<String> items) =>
    items.take(5).join('、') +
    (items.length > 5
        ? trKey('uiTransferPreviewAndMore', {'count': items.length})
        : '');

String _problemText(RowProblem problem) => switch (problem) {
  RowProblem.date => trKey('uiTransferProblemDate'),
  RowProblem.amount => trKey('uiTransferProblemAmount'),
  RowProblem.type => trKey('uiTransferProblemType'),
  RowProblem.name => trKey('uiTransferProblemName'),
  RowProblem.symbol => trKey('uiTransferProblemSymbol'),
  RowProblem.number => trKey('uiTransferProblemNumber'),
  RowProblem.day => trKey('uiTransferProblemDay'),
  RowProblem.parent => trKey('uiTransferProblemParent'),
  RowProblem.empty => trKey('uiTransferProblemEmpty'),
  RowProblem.extra => trKey('uiTransferProblemExtra'),
};

/// 匯入以前：會新增幾筆、略過幾筆與原因、會多出哪些帳戶與分類，再加上前五筆。
class ImportPreview extends StatelessWidget {
  const ImportPreview(this.draft, {super.key});

  final ImportDraft draft;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final Checked(:fresh, :skipped, :problems, :accounts, :categories) =
        draft.checked!;
    final counting = draft.counting;
    final short = draft.picked!.csv.short;
    final unused = draft.unused;
    final module = draft.module;
    final sample = draft.sent.take(_shown).toList();
    final fields = module.fields
        .where(
          (field) =>
              sample.any((row) => readField(module, row, field.key).isNotEmpty),
        )
        .take(6)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Divider(height: 8, color: p.line),
        PartTitle(
          counting
              ? trKey('uiTransferPreviewCounting')
              : fresh > 0
              ? trKey('uiTransferPreviewTitle', {'count': fresh})
              : trKey('uiTransferPreviewNothing'),
          live: true,
        ),
        PartLines([
          if (!counting && skipped > 0)
            trKey('uiTransferPreviewSkipped', {'count': skipped}),
          if (!counting && !draft.known) trKey('uiTransferPreviewUnknown'),
          if (accounts.isNotEmpty)
            trKey('uiTransferPreviewAccounts', {
              'count': accounts.length,
              'names': _names(accounts),
            }),
          if (categories.isNotEmpty)
            trKey('uiTransferPreviewCategories', {
              'count': categories.length,
              'names': _names(categories),
            }),
          if (short.isNotEmpty)
            trKey('uiTransferPreviewShort', {
              'count': short.length,
              'rows': _names([for (final row in short) '$row']),
            }),
          if (unused.isNotEmpty)
            trKey('uiTransferPreviewUnused', {
              'names': _names([for (final name in unused) columnLabel(name)]),
            }),
        ]),
        if (problems.isNotEmpty)
          SettingNotice(
            [
              trKey('uiTransferPreviewProblems', {'count': problems.length}),
              for (final (:row, :problem) in problems.take(_shown))
                trKey('uiTransferPreviewRow', {
                  'row': row,
                  'reason': _problemText(problem),
                }),
              if (problems.length > _shown)
                trKey('uiTransferPreviewMoreRows', {
                  'count': problems.length - _shown,
                }),
              trKey('uiTransferPreviewProblemsHint'),
            ].join('\n'),
            kind: NoticeKind.warn,
          ),
        Text(
          trKey('uiTransferPreviewSample'),
          style: ApType.sub.copyWith(color: p.text2),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, row) in sample.indexed) ...[
              if (index > 0) Divider(height: 1, color: p.line),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: _SampleRow([
                  for (final field in fields)
                    if (readField(module, row, field.key) case final text
                        when text.isNotEmpty)
                      (field.title, cellText(field, text)),
                ]),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// 一筆的每一欄，欄名在前、內容在後，放不下就換行。
class _SampleRow extends StatelessWidget {
  const _SampleRow(this.cells);

  final List<(String, String)> cells;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Wrap(
      spacing: 16,
      runSpacing: 2,
      children: [
        for (final (name, text) in cells)
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$name\u2002',
                  style: TextStyle(color: context.ap.text2),
                ),
                TextSpan(
                  text: text,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ],
            ),
            style: ApType.body,
          ),
      ],
    ),
  );
}
