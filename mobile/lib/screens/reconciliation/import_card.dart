import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/settings_notice.dart';
import 'format_fields.dart';
import 'limits.dart';
import 'reconcile_parts.dart';
import 'statement.dart';
import 'statement_import.dart';
import 'statement_preview.dart';

/// 「對一份新的明細」：選檔案、選帳戶、看有沒有讀對、開始比對。
class ImportCard extends StatefulWidget {
  const ImportCard({
    super.key,
    required this.draft,
    required this.today,
    required this.onDone,
  });

  final StatementImport draft;
  final String today;

  /// 比對好了，打開這一次的結果。
  final ValueChanged<String> onDone;

  @override
  State<ImportCard> createState() => _ImportCardState();
}

class _ImportCardState extends State<ImportCard>
    with AutomaticKeepAliveClientMixin {
  final _file = GlobalKey(), _account = GlobalKey();

  @override
  bool get wantKeepAlive => true;

  StatementImport get _draft => widget.draft;

  Future<void> _compare() async {
    FocusScope.of(context).unfocus();
    final id = await _draft.compare();
    if (!mounted) return;
    if (id != null) return widget.onDone(id);
    // 欄位在上面，按鈕在下面，要捲過去才看得到原因。
    final spot = switch (_draft.problem?.spot) {
      ImportSpot.file => _file,
      ImportSpot.account => _account,
      _ => null,
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = spot?.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(target, alignment: .1);
      }
    });
  }

  String? _error(ImportSpot spot) =>
      _draft.problem?.spot == spot ? _draft.problem!.text : null;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = context.ap;
    final file = _draft.file;
    return ApCard(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          _Inset(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    trKey('uiReconcileImportTitle'),
                    style: ApType.section,
                  ),
                ),
                Text(
                  trKey('uiReconcileImportHint'),
                  style: ApType.body.copyWith(color: p.text2),
                ),
              ],
            ),
          ),
          AbsorbPointer(
            absorbing: _draft.busy || _draft.reading,
            child: AnimatedOpacity(
              opacity: _draft.busy ? .6 : 1,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : ApTime.toggle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  _Inset(
                    key: _file,
                    child: _FileField(
                      name: file?.name,
                      error: _error(ImportSpot.file),
                      reading: _draft.reading,
                      onPick: _draft.pick,
                    ),
                  ),
                  _Inset(key: _account, child: _accountField()),
                  if (_draft.garbled > 0 && file != null)
                    _Inset(
                      child: SettingNotice(
                        trKey('uiAppReconcileGarbled', {
                          'count': _draft.garbled,
                        }),
                      ),
                    ),
                  if (file != null && !file.csv)
                    _Inset(
                      child: SettingNotice(
                        trKey('uiReconcileImportOfx'),
                        kind: NoticeKind.info,
                      ),
                    ),
                  if (_draft.format case final format?) ..._statement(format),
                ],
              ),
            ),
          ),
          if (_draft.tooMany)
            _Inset(
              child: SettingNotice(
                trKey('uiReconcileImportTooMany', {
                  'count': formatMoney(_draft.total),
                  'max': formatMoney(maxStatementRows),
                }),
                kind: NoticeKind.bad,
                live: true,
              ),
            ),
          if (_error(ImportSpot.form) case final error?)
            _Inset(
              child: SettingNotice(
                _draft.problem!.rows.join('\n'),
                title: error,
                kind: NoticeKind.bad,
                live: true,
              ),
            ),
          _Inset(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                ApButton(
                  label: trKey('uiReconcileImportCompare'),
                  large: true,
                  busy: _draft.busy,
                  onPressed: _draft.blocked ? null : _compare,
                ),
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    trKey(
                      _draft.busy
                          ? 'uiReconcileImportWorking'
                          : 'uiReconcileImportSafe',
                    ),
                    style: ApType.sub.copyWith(color: p.text2),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _accountField() {
    final refs = _draft.refs;
    final data = refs.data;
    if (data == null && refs.error != null) {
      return UnreadNotice(
        trKey('uiReconcileImportAccountsFailed'),
        onRetry: refs.load,
      );
    }
    if (data == null) {
      return const ApSkeleton(
        child: ApBone(height: ApLayout.touch, radius: ApCorner.control),
      );
    }
    final account = _draft.account;
    return ApSelect<String>(
      label: trKey('uiReconcileImportAccount'),
      options: [
        for (final one in data.accounts) ApOption(one.id, one.name),
        ApOption(StatementImport.all, trKey('uiReconcileImportAllAccounts')),
      ],
      value: _draft.accountId,
      error: _error(ImportSpot.account),
      helper: _draft.accountId == StatementImport.all
          ? trKey('uiReconcileImportAllHint')
          : account != null && account.currency.toUpperCase() != 'TWD'
          ? trKey('uiReconcileImportForeignHint')
          : null,
      onChanged: _draft.chooseAccount,
    );
  }

  List<Widget> _statement(StatementFormat format) {
    final readable = _draft.formatProblem == null && _draft.openQuote == 0;
    final saved = _draft.formats.data
        ?.where((one) => one.id == _draft.formatId)
        .firstOrNull;
    return [
      if (_draft.openQuote > 0)
        _Inset(
          child: SettingNotice(
            trKey('uiReconcilePreviewOpenQuote', {'line': _draft.openQuote}),
            kind: NoticeKind.bad,
            live: true,
          ),
        ),
      if (readable && _draft.good.isNotEmpty)
        _Inset(
          child: StatementPreview(rows: _draft.good, today: widget.today),
        ),
      if (readable && _draft.good.isEmpty)
        _Inset(
          child: SettingNotice(
            '${trKey('uiReconcilePreviewNoneTitle')}\n'
            '${trKey('uiReconcilePreviewNoneHint')}',
            live: true,
          ),
        ),
      if (readable && _draft.good.isNotEmpty && _draft.bad.isNotEmpty)
        _Inset(
          child: BadRowsNotice(
            rows: _draft.bad,
            skip: _draft.skipBad,
            onSkip: _draft.setSkipBad,
          ),
        ),
      ReconcileFold(
        title: trKey('uiReconcileFormatTitle'),
        hint: saved == null
            ? null
            : trKey('uiReconcileFormatUsing', {'name': saved.name}),
        open: _draft.adjusting,
        onToggle: _draft.toggleAdjusting,
        child: FormatFields(draft: _draft, format: format),
      ),
    ];
  }
}

class _Inset extends StatelessWidget {
  const _Inset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: child,
  );
}

class _FileField extends StatelessWidget {
  const _FileField({
    required this.name,
    required this.error,
    required this.reading,
    required this.onPick,
  });

  final String? name, error;
  final bool reading;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final name = this.name;
    return ApFieldFrame(
      label: trKey('uiReconcileImportFile'),
      helper: trKey('uiAppReconcileFileHint'),
      error: error,
      child: Material(
        color: name == null ? p.surface2 : p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ApCorner.control),
          side: BorderSide(color: error == null ? p.lineStrong : p.danger),
        ),
        child: name == null
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ApButton.outline(
                    label: trKey('uiReconcileImportChoose'),
                    icon: ApIcons.upload,
                    busy: reading,
                    onPressed: onPick,
                  ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                child: Row(
                  children: [
                    Icon(ApIcons.fileText, size: 20, color: p.text2),
                    const SizedBox(width: 10),
                    Expanded(child: Text(name, style: ApType.row)),
                    ApButton.text(
                      label: trKey('uiReconcileImportChange'),
                      busy: reading,
                      onPressed: onPick,
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
