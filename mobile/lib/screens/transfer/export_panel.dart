import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanPick;
import '../settings/settings_parts.dart';
import 'export_model.dart';
import 'import_modules.dart';

/// 匯出成試算表：五種資料，可以選期間和格式。
class ExportPanel extends StatelessWidget {
  const ExportPanel({super.key, required this.model, required this.ledgerId});

  final ExportModel model;
  final String ledgerId;

  Future<void> _pick(
    BuildContext context,
    DateTime? now,
    ValueChanged<DateTime> onPicked,
  ) async {
    final today = LedgerClock.today();
    final day = await apPickDate(context, initial: now ?? today, today: today);
    if (day != null) model.change(() => onPicked(day));
  }

  Widget _day(
    BuildContext context,
    String label,
    DateTime? day,
    ValueChanged<DateTime?> set, {
    String? error,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: PlanPick(
          label: label,
          value: day == null
              ? trKey('uiAppTransferNoLimit')
              : '${day.year}/${day.month}/${day.day}',
          icon: ApIcons.calendarDays,
          error: error,
          onTap: model.busy != null ? null : () => _pick(context, day, set),
        ),
      ),
      if (day != null)
        Padding(
          // 和下面的框對齊，不是和標籤。
          padding: EdgeInsets.only(
            top: MediaQuery.textScalerOf(context).scale(20) + 6,
          ),
          child: ApIconButton(
            icon: ApIcons.x,
            label: trKey('uiAppTransferClearDay', {'name': label}),
            onPressed: model.busy != null
                ? null
                : () => model.change(() => set(null)),
          ),
        ),
    ],
  );

  Widget _fields(BuildContext context) {
    final from = _day(
      context,
      trKey('featuresDataTransferExportStartDate'),
      model.from,
      (day) => model.from = day,
    );
    final to = _day(
      context,
      trKey('featuresDataTransferExportEndDate'),
      model.to,
      (day) => model.to = day,
      error: model.backwards ? trKey('uiTransferExportBackwards') : null,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            SettingNotice(
              trKey(
                amountsHidden.value
                    ? 'uiTransferExportHiddenNow'
                    : 'uiTransferExportReal',
              ),
              kind: amountsHidden.value ? NoticeKind.warn : NoticeKind.info,
            ),
            if (box.maxWidth >= 440 && !bigText(context))
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Expanded(child: from),
                  Expanded(child: to),
                ],
              )
            else ...[
              from,
              to,
            ],
            ApSelect<bool>(
              label: trKey('featuresDataTransferExportFormat'),
              value: model.excel,
              options: [
                ApOption(false, trKey('featuresDataTransferExportFormatCsv')),
                ApOption(true, trKey('featuresDataTransferExportFormatXlsx')),
              ],
              onChanged: model.busy != null
                  ? null
                  : (excel) => model.change(() => model.excel = excel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(ModuleRule module) {
    final name = module.kind.label;
    final action = trKey(
      model.excel
          ? 'featuresDataTransferExportXlsx'
          : 'featuresDataTransferExportCsv',
    );
    final onTap = model.backwards || model.busy != null
        ? null
        : () => model.save(module, ledgerId);
    return SettingRow(
      name: name,
      hint: trKey(
        !module.dated
            ? 'uiTransferExportNoRange'
            : model.from != null || model.to != null
            ? 'uiTransferExportInRange'
            : 'uiTransferExportEverything',
      ),
      trailing: Semantics(
        label: trKey('uiTransferExportActionOf', {
          'action': action,
          'name': name,
        }),
        button: true,
        enabled: onTap != null,
        excludeSemantics: true,
        onTap: onTap,
        child: ApButton.outline(
          label: action,
          icon: ApIcons.download,
          busy: model.busy == module.kind,
          onPressed: onTap,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, amountsHidden]),
    builder: (context, _) {
      final outcome = model.outcome;
      return SettingGroup(
        title: trKey('uiTransferExportTitle'),
        hint: trKey('uiTransferExportHint'),
        rows: [
          _fields(context),
          for (final module in transferModules) _row(module),
        ],
        foot: [
          if (outcome != null && isSameLedger(outcome.ledgerId, ledgerId))
            SettingNotice(
              outcome.text,
              key: ObjectKey(outcome),
              kind: outcome.good ? NoticeKind.good : NoticeKind.bad,
              live: true,
            ),
        ],
      );
    },
  );
}
