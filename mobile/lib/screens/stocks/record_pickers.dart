import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import 'invest_models.dart';
import 'invest_text.dart';
import 'record_data.dart';

/// 選股票。最後一項是新增，回傳空字串。取消時是 null。
Future<String?> pickStock(
  BuildContext context,
  RecordData data, {
  required String current,
  bool heldOnly = false,
  bool canAdd = true,
}) async {
  // 有持股的排前面，賣光的還可以再買。
  final stocks = [
    ...data.stocks.where((s) => s.held),
    if (!heldOnly) ...data.stocks.where((s) => !s.held),
  ];
  final picked = await apPickOption<String>(
    context,
    title: investText('PickStock'),
    value: current,
    options: [
      for (final s in stocks)
        ApOption(
          s.id,
          s.name,
          detail: s.held
              ? '${s.symbol} · ${investText('Shares', {'count': sharesText(s.shares)})}'
              : s.symbol,
        ),
      if (canAdd)
        ApOption(
          '',
          investText('AddStock'),
          leading: const Icon(ApIcons.plus, size: 20),
        ),
    ],
  );
  return picked?.value;
}

/// 選帳戶。「不指定帳戶」回傳空字串，取消時是 null。
Future<String?> pickRecordAccount(
  BuildContext context,
  List<InvestAccount> accounts, {
  required String current,
  required String title,
  bool optional = true,
}) async {
  final picked = await apPickOption<String>(
    context,
    title: title,
    value: current,
    options: [
      for (final a in [
        ...accounts.where((a) => a.securities),
        ...accounts.where((a) => !a.securities),
      ])
        ApOption(a.id, a.name, detail: a.currency),
      if (optional) ApOption('', trKey('uiAddNoAccount')),
    ],
  );
  return picked?.value;
}

/// 選今天以前的日期。
Future<DateTime?> pickPastDay(BuildContext context, DateTime current) {
  final today = LedgerClock.today();
  return apPickDate(context, initial: current, last: today, today: today);
}

/// 改備註，取消時是 null。
Future<String?> editRecordNote(BuildContext context, String note) {
  final controller = TextEditingController(text: note);
  return apShowSheet<String>(
    context,
    title: trKey('featuresCommonNote'),
    doneLabel: trKey('uiAppDone'),
    onDone: () =>
        Navigator.of(context, rootNavigator: true).pop(controller.text),
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: ApField(
        label: trKey('mobileLegacyNoteOptional'),
        controller: controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (text) => Navigator.pop(context, text),
      ),
    ),
  );
}
