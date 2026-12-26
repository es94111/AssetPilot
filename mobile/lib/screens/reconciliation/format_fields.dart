import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/reconciliation_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../offline/connectivity_service.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart';
import '../plan/plan_save.dart' show planUncertain;
import '../settings/settings_notice.dart';
import 'statement.dart';
import 'statement_guess.dart';
import 'statement_import.dart';

/// 檔案的格式：欄位對應、分隔符號、日期寫法。平常自動認得，認錯時才要動。
class FormatFields extends StatefulWidget {
  const FormatFields({super.key, required this.draft, required this.format});

  final StatementImport draft;
  final StatementFormat format;

  @override
  State<FormatFields> createState() => _FormatFieldsState();
}

class _FormatFieldsState extends State<FormatFields> {
  late final _skip = TextEditingController(text: '${_format.skipRows}');
  final _name = TextEditingController();
  bool _saving = false, _deleting = false;
  String? _error;

  StatementImport get _draft => widget.draft;
  StatementFormat get _format => widget.format;
  bool get _busy => _saving || _deleting;

  @override
  void didUpdateWidget(FormatFields old) {
    super.didUpdateWidget(old);
    // 套用別的格式時跟著換；自己正在打的不動，清空時才不會馬上變回 0。
    if ((int.tryParse(_skip.text) ?? 0) != _format.skipRows) {
      _skip.text = '${_format.skipRows}';
    }
  }

  @override
  void dispose() {
    _skip.dispose();
    _name.dispose();
    super.dispose();
  }

  /// 沒有標題列時，欄名是 #1、#2。
  static String _label(String header) => header.startsWith('#')
      ? switch (int.tryParse(header.substring(1))) {
          final number? => trKey('uiReconcileFormatNth', {'number': number}),
          null => header,
        }
      : header;

  void _setColumn(StatementColumn column, String name) {
    final columns = {..._format.columns}..remove(column);
    if (name.isNotEmpty) {
      // 金額只能用一種寫法，選了一邊就清掉另一邊，不必自己先清。
      switch (column) {
        case StatementColumn.amount:
          columns
            ..remove(StatementColumn.debit)
            ..remove(StatementColumn.credit);
        case StatementColumn.debit || StatementColumn.credit:
          columns.remove(StatementColumn.amount);
        case _:
      }
      columns[column] = name;
    }
    _draft.changeFormat(_format.copyWith(columns: columns));
  }

  /// 送出存好或刪除。沒收到回應時重讀清單，讓人自己看有沒有做好。
  Future<bool> _act(Future<void> Function() send) async {
    if (!ConnectivityService.instance.online) {
      setState(() => _error = trKey('uiReconcileImportOffline'));
      return false;
    }
    setState(() => _error = null);
    try {
      await ApiClient.instance.inLedger(_draft.ledgerId, send);
      await _draft.formats.load();
      return true;
    } catch (error) {
      final unsure = planUncertain(error);
      if (unsure) await _draft.formats.load();
      if (mounted) {
        setState(
          () => _error = unsure
              ? trKey('uiReconcileFormatUnsure')
              : plainError(error),
        );
      }
      return false;
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      return setState(() => _error = trKey('uiReconcileFormatNeedName'));
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    var id = '';
    final format = _format;
    final done = await _act(() async {
      id = await ApiClient.instance.saveReconcileFormat(name, format.toJson());
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!done) return;
    _name.clear();
    _draft.useSaved(id, format);
    apToast(context, trKey('uiReconcileFormatSavedAs', {'name': name}));
  }

  Future<void> _delete(SavedFormat saved) async {
    final sure = await apConfirm(
      context,
      title: trKey('uiReconcileFormatDeleteAsk', {'name': saved.name}),
      message: trKey('uiReconcileFormatDeleteHint'),
      confirmLabel: trKey('uiReconcileFormatDeleteYes'),
      danger: true,
    );
    if (!sure || !mounted) return;
    setState(() => _deleting = true);
    final done = await _act(
      () => ApiClient.instance.deleteReconcileFormat(saved.id),
    );
    if (!mounted) return;
    setState(() => _deleting = false);
    if (!done) return;
    _draft.forgetSaved();
    apToast(context, trKey('uiReconcileFormatDeleted', {'name': saved.name}));
  }

  @override
  Widget build(BuildContext context) {
    final formats = _draft.formats;
    final saved = formats.data ?? const <SavedFormat>[];
    final using = saved.where((one) => one.id == _draft.formatId).firstOrNull;
    final problem = _draft.formatProblem;
    return AbsorbPointer(
      absorbing: _busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _inset([
            if (problem != null)
              SettingNotice(
                trKey(
                  switch (problem.problem) {
                    FormatProblem.missingDate => 'uiReconcileFormatMissingDate',
                    FormatProblem.missingAmount =>
                      'uiReconcileFormatMissingAmount',
                    FormatProblem.conflictingAmount =>
                      'uiReconcileFormatConflictingAmount',
                    FormatProblem.missingColumn =>
                      'uiReconcileFormatMissingColumn',
                  },
                  {'name': _label(problem.column)},
                ),
                live: true,
              ),
            if (formats.error != null)
              UnreadNotice(
                trKey('uiReconcileFormatLoadFailed'),
                onRetry: formats.load,
              ),
            _Fields([
              if (saved.isNotEmpty)
                ApSelect<SavedFormat>(
                  label: trKey('uiReconcileFormatSaved'),
                  options: [
                    for (final one in saved)
                      if (one.format != null) ApOption(one, one.name),
                  ],
                  value: using,
                  onChanged: _draft.applySaved,
                ),
              ApSelect<int>(
                label: trKey('uiReconcileFormatTemplate'),
                options: [
                  for (final (index, key) in const [
                    'featuresReconciliationTemplatesSignedAmount',
                    'featuresReconciliationTemplatesDebitCredit',
                    'featuresReconciliationTemplatesCreditCard',
                  ].indexed)
                    ApOption(index, trKey(key)),
                ],
                value: null,
                onChanged: (index) => _draft.changeFormat(
                  statementTemplates[index].copyWith(
                    delimiter: _format.delimiter,
                    skipRows: _format.skipRows,
                    hasHeader: _format.hasHeader,
                  ),
                ),
              ),
            ]),
            _Fields([
              _column(StatementColumn.date, 'uiReconcileFormatColumnDate'),
              _column(
                StatementColumn.description,
                'uiReconcileFormatColumnDescription',
              ),
              _column(StatementColumn.amount, 'uiReconcileFormatColumnAmount'),
              _column(StatementColumn.debit, 'uiReconcileFormatColumnDebit'),
              _column(StatementColumn.credit, 'uiReconcileFormatColumnCredit'),
              _column(StatementColumn.fitid, 'uiReconcileFormatColumnFitid'),
            ]),
            Text(
              trKey('uiReconcileFormatAmountHint'),
              style: ApType.sub.copyWith(color: context.ap.text2),
            ),
            _Fields([
              ApSelect<bool>(
                label: trKey('uiReconcileFormatSign'),
                options: [
                  ApOption(false, trKey('uiReconcileFormatSignBank')),
                  ApOption(true, trKey('uiReconcileFormatSignCard')),
                ],
                value: _format.card,
                onChanged: (card) =>
                    _draft.changeFormat(_format.copyWith(card: card)),
              ),
              ApSelect<String>(
                label: trKey('uiReconcileFormatDate'),
                options: [
                  for (final format in statementDateFormats)
                    ApOption(
                      format,
                      format == 'auto'
                          ? trKey('uiReconcileFormatDateAuto')
                          : format,
                    ),
                ],
                value: _format.dateFormat,
                onChanged: (format) =>
                    _draft.changeFormat(_format.copyWith(dateFormat: format)),
              ),
              ApSelect<String>(
                label: trKey('uiReconcileFormatDelimiter'),
                options: [
                  for (final (index, key) in const [
                    'uiReconcileFormatDelimitersComma',
                    'uiReconcileFormatDelimitersSemicolon',
                    'uiReconcileFormatDelimitersTab',
                  ].indexed)
                    ApOption(statementDelimiters[index], trKey(key)),
                ],
                value: _format.delimiter,
                onChanged: (delimiter) =>
                    _draft.changeFormat(_format.copyWith(delimiter: delimiter)),
              ),
              ApField(
                label: trKey('uiReconcileFormatSkip'),
                controller: _skip,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(3),
                ],
                onChanged: (text) => _draft.changeFormat(
                  _format.copyWith(
                    skipRows: (int.tryParse(text) ?? 0).clamp(0, maxSkipRows),
                  ),
                ),
              ),
            ]),
          ]),
          const SizedBox(height: 8),
          ApSwitchRow(
            title: trKey('uiReconcileFormatHeader'),
            value: _format.hasHeader,
            onChanged: (value) => _draft.changeFormat(
              _format.copyWith(hasHeader: value, columns: const {}),
            ),
          ),
          const SizedBox(height: 8),
          _inset([
            Divider(height: 1, color: context.ap.line),
            ApField(
              label: trKey('uiReconcileFormatName'),
              helper: trKey('uiReconcileFormatNameHint'),
              controller: _name,
              textInputAction: TextInputAction.done,
              inputFormatters: [LengthLimitingTextInputFormatter(60)],
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) {
                if (problem == null) _save();
              },
            ),
            if (_error case final error?)
              SettingNotice(error, kind: NoticeKind.bad, live: true),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ApButton.outline(
                  label: trKey('uiReconcileFormatSave'),
                  busy: _saving,
                  onPressed: problem == null ? _save : null,
                ),
                if (using != null)
                  ApButton.danger(
                    label: trKey('uiReconcileFormatDelete'),
                    busy: _deleting,
                    onPressed: () => _delete(using),
                  ),
              ],
            ),
          ]),
        ],
      ),
    );
  }

  /// 開關那一列自己有左右的空白，其他的在這裡加，文字才會對齊。
  static Widget _inset(List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: children,
    ),
  );

  Widget _column(StatementColumn column, String labelKey) {
    final value = _format.column(column);
    final headers = _draft.headers;
    return ApSelect<String>(
      label: trKey(labelKey),
      options: [
        // 日期一定要選，所以沒有「沒有」。
        if (column != StatementColumn.date)
          ApOption('', trKey('uiReconcileFormatNoColumn')),
        for (final header in headers) ApOption(header, _label(header)),
        if (value.isNotEmpty && !headers.contains(value))
          ApOption(value, _label(value)),
      ],
      value: value,
      onChanged: (name) => _setColumn(column, name),
    );
  }
}

/// 欄位的格子：夠寬時兩個一排。
class _Fields extends StatelessWidget {
  const _Fields(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final two =
          box.maxWidth >= 480 &&
          MediaQuery.textScalerOf(context).scale(16) < 22;
      final width = two ? (box.maxWidth - 16) / 2 : box.maxWidth;
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}
