import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/transfer_api.dart';
import '../../l10n.dart';
import '../../offline/offline_draft_core.dart'
    show isPersonalLedgerId, isSameLedger;
import '../../ui/ui.dart';
import '../ledger_title.dart' show LedgerName, ledgerNameOf;
import '../settings/settings_parts.dart'
    show NoticeKind, SettingGroup, SettingNotice, bigText;
import 'import_draft.dart';
import 'import_job.dart';
import 'import_modules.dart';
import 'import_preview.dart';
import 'import_result.dart';
import 'mapping_sheet.dart';
import 'tracked_job.dart';
import 'transfer_parts.dart';

/// 匯入：選檔案 → 自動認出是什麼資料 → 對應欄位 → 看會新增幾筆 → 匯入 → 結果。
class ImportPanel extends StatelessWidget {
  const ImportPanel({
    super.key,
    required this.draft,
    required this.running,
    required this.switched,
    required this.onSend,
  });

  final ImportDraft draft;

  /// 這本帳進行中的匯入，這支手機送出的和別處送出的都算。
  final ValueListenable<ImportProgress?> running;

  /// 選好檔案以後換了帳本，檔案已經收起來。
  final bool switched;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final job = ImportJob.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([draft, job, running, amountsHidden]),
      builder: (context, _) {
        final picked = draft.picked;
        final elsewhere = !job.busy && running.value != null;
        final done = job.phase == JobPhase.done;
        // 正在做或沒做成的說明，放在剛才按的按鈕旁邊。
        final status = job.phase == JobPhase.idle || done
            ? null
            : _JobStatus(running.value);
        return SettingGroup(
          title: trKey('uiTransferImportTitle'),
          hint: trKey('uiTransferImportHint'),
          foot: [
            const SizedBox.shrink(), // 和上面的說明隔開
            if (elsewhere) _ProgressBox(running.value, elsewhere: true),
            if (switched)
              LedgerName(
                ledgerId: draft.ledgerId,
                builder: (_, name) => SettingNotice(
                  trKey('uiAppTransferLedgerSwitched', {
                    'ledger': name ?? trKey('ledgerPersonal'),
                  }),
                  live: true,
                ),
              ),
            if (done) ...[
              Divider(height: 8, color: context.ap.line),
              ImportResultView(
                key: ObjectKey(job.result),
                order: job.order!,
                reply: job.result!,
                fromLog: job.fromLog,
              ),
            ],
            if (picked == null) ?status,
            if (draft.failure.isNotEmpty)
              SettingNotice(draft.failure, kind: NoticeKind.bad, live: true),
            if (picked == null)
              _Choose(draft, another: done, locked: job.busy)
            else
              _File(draft, locked: job.busy),
            if (picked == null && !done) const _Columns(),
            if (picked != null) ..._chosen(context, status, elsewhere),
          ],
        );
      },
    );
  }

  List<Widget> _chosen(BuildContext context, Widget? status, bool elsewhere) {
    final job = ImportJob.instance;
    final locked = job.busy;
    final PickedCsv(:csv, :rows) = draft.picked!;
    final missing = draft.missing;
    final checked = draft.checked;
    final counting = draft.counting;
    final fresh = checked?.fresh ?? 0;
    final go = checked != null && !counting && fresh > 0
        ? trKey('uiTransferImportGo', {'count': fresh})
        : checked != null && !counting
        ? trKey('uiTransferImportGoAnyway')
        : trKey('uiTransferImportGoPlain');
    final send = draft.ready && !elsewhere && !counting && !locked
        ? onSend
        : null;
    return [
      SizedBox(
        width: double.infinity,
        child: ApSelect<TransferKind>(
          label: trKey('uiTransferImportKind'),
          helper: trKey('uiTransferImportKindHint'),
          value: draft.kind,
          options: [
            for (final module in transferModules)
              ApOption(module.kind, module.kind.label),
          ],
          onChanged: locked ? null : draft.setKind,
        ),
      ),
      if (missing.isNotEmpty)
        SettingNotice(
          trKey('uiTransferMapMissing', {
            'names': missing.map((field) => '「${field.title}」').join(),
          }),
          live: true,
        ),
      if (csv.renamed.isNotEmpty)
        SettingNotice(
          [
            trKey('uiTransferMapRenamed'),
            for (final name in csv.renamed)
              trKey('uiTransferMapRenamedAs', {
                'name': name,
                // 不知道這一欄是不是金額，隱藏時一律不顯示。
                'text': amountsHidden.value
                    ? hiddenAmount
                    : shorten(
                        rows
                                .map((row) => row[name] ?? '')
                                .where((text) => text.isNotEmpty)
                                .firstOrNull ??
                            '',
                      ),
              }),
          ].join('\n'),
          kind: NoticeKind.info,
        ),
      TransferRow(
        title: trKey('uiTransferMapTitle'),
        hint: missing.isNotEmpty
            ? null
            : trKey('uiTransferMapCount', {
                'count': draft.mapping.values
                    .where((from) => from.isNotEmpty)
                    .length,
              }),
        onTap: locked ? null : () => showMapping(context, draft),
      ),
      if (checked != null) ImportPreview(draft),
      ?status,
      SizedBox(
        width: double.infinity,
        child: fresh == 0 && checked != null && !counting && !locked
            ? ApButton.outline(label: go, large: true, onPressed: send)
            : ApButton(label: go, large: true, busy: locked, onPressed: send),
      ),
      if (!locked) _Into(draft.ledgerId),
    ];
  }
}

/// 會存進哪一本帳。
class _Into extends StatelessWidget {
  const _Into(this.ledgerId);

  final String ledgerId;

  @override
  Widget build(BuildContext context) {
    final personal = isPersonalLedgerId(ledgerId);
    return LedgerName(
      ledgerId: ledgerId,
      builder: (context, name) => PartLines([
        trKey(
          personal ? 'uiTransferImportInto' : 'uiTransferImportIntoShared',
          {
            'ledger': personal
                ? trKey('ledgerPersonal')
                : name ?? trKey('uiAppLedgerShared'),
          },
        ),
      ]),
    );
  }
}

class _Choose extends StatelessWidget {
  const _Choose(this.draft, {required this.another, required this.locked});

  final ImportDraft draft;

  /// 剛匯入完一個。
  final bool another;
  final bool locked;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      ApButton.outline(
        label: draft.reading
            ? trKey('uiAppTransferReading')
            : trKey(
                another ? 'uiTransferImportAnother' : 'uiTransferImportChoose',
              ),
        icon: ApIcons.upload,
        large: true,
        busy: draft.reading,
        onPressed: locked ? null : () => _choose(draft),
      ),
      PartLines([trKey('uiTransferImportFileHint')]),
    ],
  );
}

/// 換了檔案，上一次的結果就收起來。
void _choose(ImportDraft draft) {
  final job = ImportJob.instance;
  draft.choose(
    onPicked: () {
      if (!job.busy) job.clear();
    },
  );
}

/// 選好的檔案。
class _File extends StatelessWidget {
  const _File(this.draft, {required this.locked});

  final ImportDraft draft;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final picked = draft.picked!;
    final words = Row(
      children: [
        Icon(ApIcons.fileSpreadsheet, size: 22, color: context.ap.text2),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(picked.name, style: ApType.row),
              Text(
                trKey('uiTransferImportRows', {
                  'count': picked.csv.rows.length,
                }),
                style: ApType.sub.copyWith(color: context.ap.text2),
              ),
            ],
          ),
        ),
      ],
    );
    final change = ApButton.text(
      label: trKey('uiTransferImportChange'),
      onPressed: locked ? null : () => _choose(draft),
    );
    return bigText(context)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [words, change],
          )
        : Row(
            children: [
              Expanded(child: words),
              change,
            ],
          );
  }
}

/// 檔案可以有哪些欄位。
class _Columns extends StatelessWidget {
  const _Columns();

  @override
  Widget build(BuildContext context) => Fold(
    title: trKey('uiTransferImportColumnsTitle'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        for (final module in transferModules)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(module.kind.label, style: ApType.row),
              Text(
                [
                  for (final field in module.fields)
                    '${field.title}'
                        '${field.required ? trKey('uiTransferImportMust') : ''}',
                ].join('、'),
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
            ],
          ),
        PartLines([trKey('uiTransferImportColumnsHint')]),
      ],
    ),
  );
}

/// 剛送出的匯入現在怎麼樣。
class _JobStatus extends StatelessWidget {
  const _JobStatus(this.progress);

  final ImportProgress? progress;

  @override
  Widget build(BuildContext context) {
    final job = ImportJob.instance;
    final order = job.order!;
    final status = switch (job.phase) {
      JobPhase.sending => _ProgressBox(progress, order: order),
      JobPhase.checking => SettingNotice(
        trKey('uiAppTransferChecking'),
        live: true,
      ),
      JobPhase.unknown => SettingNotice(
        job.message,
        live: true,
        action: job.canCheckAgain
            ? ApButton.outline(
                label: trKey('uiAppTransferCheckAgain'),
                onPressed: job.checkAgain,
              )
            : null,
      ),
      _ => SettingNotice(job.message, kind: NoticeKind.bad, live: true),
    };
    if (isSameLedger(order.ledgerId, job.api.activeLedgerId)) return status;
    // 送出後才換到別本帳，要說這是哪一本的。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        PartLines([
          trKey('uiAppTransferToLedger', {
            'ledger':
                ledgerNameOf(order.ledgerId) ?? trKey('uiAppLedgerShared'),
          }),
        ]),
        status,
      ],
    );
  }
}

String _phaseText(String phase) => switch (phase) {
  'parsing' => trKey('uiTransferProgressPhaseParsing'),
  'validating' => trKey('uiTransferProgressPhaseValidating'),
  'auto_create' => trKey('uiTransferProgressPhaseAuto_create'),
  'writing' => trKey('uiTransferProgressPhaseWriting'),
  'pairing' => trKey('uiTransferProgressPhasePairing'),
  'finalizing' => trKey('uiTransferProgressPhaseFinalizing'),
  'matching' => trKey('uiTransferProgressPhaseMatching'),
  _ => '',
};

class _ProgressBox extends StatelessWidget {
  const _ProgressBox(this.progress, {this.order, this.elsewhere = false});

  final ImportProgress? progress;
  final ImportOrder? order;

  /// 不是在這裡按的，例如別台裝置，或上次離開時還沒做完的。
  final bool elsewhere;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final now = progress;
    final all = now == null || now.total == 0 ? order?.sent ?? 0 : now.total;
    final count = (now?.processed ?? 0).clamp(0, all);
    final text = now == null
        ? trKey('uiTransferProgressPlain', {'total': all})
        : trKey('uiTransferProgressCount', {'count': count, 'total': all});
    final phase = _phaseText(now?.phase ?? '');
    final hint = trKey(
      elsewhere ? 'uiTransferProgressElsewhereHint' : 'uiAppTransferLeave',
    );
    return Semantics(
      container: true,
      label: trKey('uiTransferProgressLabel'),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: p.surface2,
          borderRadius: BorderRadius.circular(ApCorner.control),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              elsewhere ? trKey('uiTransferProgressElsewhere') : text,
              style: ApType.row,
            ),
            if (now != null)
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: all == 0 ? 0 : count / all,
                    minHeight: 8,
                    color: p.text,
                    backgroundColor: p.line,
                  ),
                ),
              ),
            Text(
              phase.isEmpty ? hint : '$phase。$hint',
              style: ApType.sub.copyWith(color: p.text2),
            ),
          ],
        ),
      ),
    );
  }
}
