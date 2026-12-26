import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../add/ledger_pin.dart';
import '../ledger_title.dart' show OtherLedgerNote;
import 'account_conflict.dart';
import 'account_fields.dart';
import 'account_rules.dart';
import 'account_saver.dart';

/// 新增或編輯帳戶。有存好時回傳 true。
class AccountFormScreen extends StatefulWidget {
  const AccountFormScreen({
    super.key,
    this.existing,
    required this.accounts,
    this.pin,
  });

  final Account? existing;

  /// 從還款打開時，存到還款的那本帳。
  final LedgerPin? pin;

  /// 目前的帳戶，用來選扣款帳戶。
  final List<Account> accounts;

  @override
  State<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends State<AccountFormScreen> {
  late final _pin = widget.pin ?? LedgerPin();
  late final _saver = AccountSaver(_pin.run);
  late Account? _existing = widget.existing;
  late var _fields = AccountFields(_existing);
  late Map<String, dynamic> _original = _fields.body();

  bool _saving = false;
  bool _unsure = false;
  bool _leaving = false;
  bool _currencyPicked = false;

  /// 有交易的帳戶不能換幣別。還沒問到時先當成可以，伺服器會再擋一次。
  bool _hasTransactions = false;
  String? _failure;
  bool _checked = false;

  bool get _isEdit => _existing != null;
  bool get _locked => _saving || _unsure;
  bool get _isCard => _fields.category == 'credit_card';

  @override
  void initState() {
    super.initState();
    _isEdit ? unawaited(_loadUse()) : unawaited(_loadCurrency());
  }

  @override
  void dispose() {
    if (widget.pin == null) _pin.close();
    _fields.dispose();
    super.dispose();
  }

  /// 新帳戶先用平常的幣別。已經選過幣別或打了金額就不動。
  Future<void> _loadCurrency() async {
    try {
      final reply = await _pin.run(ApiClient.instance.defaultCurrency);
      final code = '${reply['defaultCurrency'] ?? ''}'.toUpperCase();
      if (!mounted || _locked || _currencyPicked || code.length != 3) return;
      if (_fields.opening.text.trim().isNotEmpty) return;
      setState(() {
        _fields.currency = code;
        _original = {..._original, 'currency': code};
      });
    } catch (_) {
      // 問不到就用台幣。
    }
  }

  Future<void> _loadUse() async {
    try {
      final reply = await _pin.run(
        () => ApiClient.instance.accountDetail(_existing!.id),
      );
      final count = reply['referenceCount'];
      if (mounted && count is num && count > 0) {
        setState(() => _hasTransactions = true);
      }
    } catch (_) {}
  }

  Map<String, dynamic> get _changes => {
    for (final MapEntry(:key, :value) in _fields.body().entries)
      if (!_isEdit || value != _original[key]) key: value,
  };

  bool get _dirty => _fields.body().entries.any(
    (entry) => entry.value != _original[entry.key],
  );

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _checked = true);
    if (_fields.firstProblem case final problem?) {
      problem.requestFocus();
      return;
    }
    final changes = _changes;
    if (_isEdit && changes.isEmpty) return _leave(false);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _failure = null;
    });
    final outcome = await switch (_existing) {
      null => _saver.create(changes),
      final account => _saver.update(account, changes),
    };
    if (!mounted) return;
    setState(() {
      _saving = false;
      _unsure = outcome is AccountUnsure && !_isEdit;
      _failure = switch (outcome) {
        AccountRefused(:final message) => message,
        AccountGone() => trKey('uiAppAccGone'),
        AccountUnsure() => trKey('uiAppAccUnsure'),
        _ => null,
      };
    });
    switch (outcome) {
      case AccountSaved():
        unawaited(apHaptic(ApHaptic.saved));
        apToast(context, trKey('uiAppAccSaved'));
        _leave(true);
      case AccountConflict(:final latest):
        await _resolve(latest, changes);
      default:
    }
  }

  /// 別的裝置剛改過：看過兩邊再決定，不直接蓋掉。
  Future<void> _resolve(Account latest, Map<String, dynamic> mine) async {
    final choice = await showAccountConflict(
      context,
      latest: latest,
      mine: mine,
      accounts: widget.accounts,
    );
    if (choice == null || !mounted) return;
    final fields = AccountFields(latest);
    final original = fields.body();
    if (choice == AccountChoice.mine) fields.apply(mine);
    final old = _fields;
    setState(() {
      _existing = latest;
      _fields = fields;
      _original = original;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    if (choice == AccountChoice.mine) await _save();
  }

  void _leave(bool saved) {
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, saved);
    });
  }

  Future<void> _askLeave() async {
    if (_saving) return;
    final leave = await apConfirm(
      context,
      title: trKey(_unsure ? 'uiAppAccLeaveUnsure' : 'uiAppAccLeave'),
      confirmLabel: trKey('uiAppAccLeaveYes'),
      cancelLabel: trKey('uiAppAccLeaveNo'),
    );
    if (leave && mounted) _leave(false);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _leaving || (!_locked && !_dirty),
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(_askLeave());
    },
    child: ApScaffold(
      title: trKey(_isEdit ? 'uiAppAccEditTitle' : 'uiAppAccAdd'),
      // 平板上和欄位一樣寬。
      bottom: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OtherLedgerNote(_pin.ledgerId),
              if (_failure case final text?) FormFailure(text),
              ApButton(
                key: const ValueKey('account-save'),
                label: trKey(
                  _unsure
                      ? 'uiAppAccCheck'
                      : _isEdit
                      ? 'uiAddSaveEdit'
                      : 'uiAddSave',
                ),
                large: true,
                busy: _saving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
      body: AbsorbPointer(
        absorbing: _locked,
        child: ExcludeFocus(
          excluding: _locked,
          child: Opacity(
            opacity: _locked ? .55 : 1,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: _form(),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  void _touch([String? _]) => setState(() => _failure = null);

  Widget _form() {
    const gap = SizedBox(height: 18);
    final fields = _fields;
    String? error(String? key) => _checked && key != null ? trKey(key) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApField(
          label: trKey('uiAppAccName'),
          hint: trKey('uiAppAccNameHint'),
          controller: fields.name,
          focusNode: fields.nameFocus,
          error: error(fields.nameProblem),
          textInputAction: TextInputAction.next,
          inputFormatters: [LengthLimitingTextInputFormatter(64)],
          onChanged: _touch,
        ),
        gap,
        ApSelect<String>(
          label: trKey('uiAppAccType'),
          value: fields.category,
          options: [
            for (final id in {...accountCategories, fields.category})
              ApOption(
                id,
                accountTypeName(id),
                leading: AccountBadge(id, small: true),
              ),
          ],
          onChanged: (id) {
            fields.category = id;
            _touch();
          },
        ),
        gap,
        ApSelect<String>(
          label: trKey('uiAppAccCurrency'),
          value: fields.currency,
          helper: _hasTransactions ? trKey('uiAppAccCurrencyLocked') : null,
          options: [
            for (final code in {...accountCurrencies, fields.currency})
              ApOption(code, currencyName(code)),
          ],
          onChanged: _hasTransactions
              ? null
              : (code) {
                  _currencyPicked = true;
                  fields.currency = code;
                  _touch();
                },
        ),
        gap,
        ApField(
          label: trKey(_isCard ? 'uiAppAccOpeningDebt' : 'uiAppAccOpening'),
          hint: '0',
          controller: fields.opening,
          focusNode: fields.openingFocus,
          helper: trKey(
            _isCard ? 'uiAppAccOpeningDebtHint' : 'uiAppAccOpeningHint',
          ),
          error: error(fields.openingProblem),
          keyboardType: const TextInputType.numberWithOptions(
            signed: true,
            decimal: true,
          ),
          // 幣別上面已經有了，報讀時不用再念一次。
          prefix: ExcludeSemantics(
            child: _Mark(currencyMark(fields.currency).trim()),
          ),
          onChanged: _touch,
        ),
        if (_isCard) ...[gap, ..._card(error)],
        const SizedBox(height: 20),
        ApCard.rows(
          dividerInset: 16,
          rows: [
            ApSwitchRow(
              title: trKey('uiAppAccInclude'),
              subtitle: trKey('uiAppAccIncludeHint'),
              value: !fields.exclude,
              onChanged: (on) {
                fields.exclude = !on;
                _touch();
              },
            ),
            if (_isCard && _isEdit)
              ApSwitchRow(
                title: trKey('uiAppAccActive'),
                subtitle: trKey('uiAppAccActiveHint'),
                value: fields.active,
                onChanged: (on) {
                  fields.active = on;
                  _touch();
                },
              ),
          ],
        ),
      ],
    );
  }

  List<Widget> _card(String? Function(String? key) error) {
    final fields = _fields;
    final banks = widget.accounts.where((account) => account.isBank).toList();
    return [
      ApSelect<String>(
        label: trKey('uiAppAccPayFrom'),
        value: fields.linkedBankId,
        helper: trKey('uiAppAccPayFromHint'),
        options: [
          ApOption('', trKey('uiAppAccPayFromNone')),
          for (final bank in banks) ApOption(bank.id, bank.name),
        ],
        onChanged: (id) {
          fields.linkedBankId = id;
          _touch();
        },
      ),
      const SizedBox(height: 18),
      ApField(
        label: trKey('uiAppAccClosingDay'),
        hint: trKey('uiAppAccClosingDayExample'),
        controller: fields.closingDay,
        focusNode: fields.closingFocus,
        helper: trKey('uiAppAccClosingDayHint'),
        error: error(fields.closingProblem),
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: _touch,
      ),
      const SizedBox(height: 18),
      ApField(
        label: trKey('uiAppAccFeeRate'),
        hint: trKey('uiAppAccFeeRateExample'),
        controller: fields.feeRate,
        focusNode: fields.feeFocus,
        helper: trKey('uiAppAccFeeRateHint'),
        error: error(fields.feeProblem),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: _touch,
      ),
    ];
  }
}

class _Mark extends StatelessWidget {
  const _Mark(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 14, end: 8),
    child: Center(
      widthFactor: 1,
      child: Text(text, style: ApType.row.copyWith(color: context.ap.text2)),
    ),
  );
}

/// 固定在按鈕上方的失敗原因。
class FormFailure extends StatelessWidget {
  const FormFailure(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.dangerSoft,
          borderRadius: BorderRadius.circular(ApCorner.control),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(ApIcons.circleAlert, size: 20, color: p.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: ApType.body.copyWith(color: p.danger)),
            ),
          ],
        ),
      ),
    );
  }
}
