import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'import_draft.dart';
import 'import_mapping.dart';
import 'import_modules.dart';
import 'import_preview.dart' show cellText, columnLabel;
import 'transfer_parts.dart';

/// 我們的每一欄，用檔案的哪一欄。欄名一樣的已經選好，選了馬上生效。
Future<void> showMapping(BuildContext context, ImportDraft draft) =>
    apShowSheet<void>(
      context,
      title: trKey('uiTransferMapTitle'),
      builder: (_) => ListenableBuilder(
        listenable: Listenable.merge([draft, amountsHidden]),
        builder: (_, _) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: draft.picked == null
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    PartLines([trKey('uiTransferMapHint')]),
                    for (final field in draft.module.fields)
                      _MapField(draft, field),
                  ],
                ),
        ),
      ),
    );

class _MapField extends StatelessWidget {
  const _MapField(this.draft, this.field);

  final ImportDraft draft;
  final FieldRule field;

  @override
  Widget build(BuildContext context) {
    final picked = draft.picked!;
    final value = draft.mapping[field.key] ?? '';
    final shown = value.isEmpty || value.startsWith(fixedValue)
        ? null
        : picked.rows
              .take(20)
              .map((row) => row[value]?.trim() ?? '')
              .where((text) => text.isNotEmpty)
              .firstOrNull;
    final type = draft.kind == TransferKind.transactions && field.key == 'type';
    return ApSelect<String>(
      label: field.required
          ? '${field.title}${trKey('uiTransferImportMust')}'
          : field.title,
      value: value,
      helper: shown == null
          ? null
          : trKey('uiTransferMapExample', {
              'text': cellText(field, shorten(shown)),
            }),
      options: [
        ApOption(
          '',
          trKey(field.required ? 'uiTransferMapPick' : 'uiTransferMapNone'),
        ),
        for (final name in picked.csv.names) ApOption(name, columnLabel(name)),
        if (type) ...[
          ApOption('$fixedValue支出', trKey('uiTransferMapAllExpense')),
          ApOption('$fixedValue收入', trKey('uiTransferMapAllIncome')),
        ],
      ],
      onChanged: (from) => draft.setField(field.key, from),
    );
  }
}

/// 舉例的內容最多寫 40 個字。
String shorten(String text) =>
    text.characters.length > 40 ? '${text.characters.take(40)}' : text;
