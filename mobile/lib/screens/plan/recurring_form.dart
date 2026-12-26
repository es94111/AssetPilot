import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../add/add_body.dart' show validFee, validRate;
import '../add/plain_error.dart';
import '../transactions/tx_category_picker.dart';
import '../transactions/tx_refs.dart';
import 'plan_amount.dart';
import 'plan_dates.dart';
import 'plan_form.dart';
import 'plan_models.dart';
import 'plan_save.dart';
import 'plan_widgets.dart';
import 'plan_words.dart';
import 'recurring_fields.dart';
import 'recurring_preview.dart';
import 'recurring_save.dart';

/// 新增或修改一筆固定收支。存好時把要顯示的一句話交回上一頁。
class RecurringFormScreen extends StatefulWidget {
  const RecurringFormScreen({
    super.key,
    required this.refs,
    this.existing,
    this.suggestion,
  });

  final TxRefs refs;
  final Recurring? existing;

  /// 由「看起來是固定的」帶入，使用者確認後才會存。
  final RecurringSuggestion? suggestion;

  @override
  State<RecurringFormScreen> createState() => _RecurringFormScreenState();
}

class _RecurringFormScreenState extends State<RecurringFormScreen>
    with PlanSaving<RecurringFormScreen, Recurring> {
  final _rate = TextEditingController(), _fee = TextEditingController();
  final _note = TextEditingController();
  final _amountKey = GlobalKey(), _rateKey = GlobalKey();
  final _feeKey = GlobalKey(), _categoryKey = GlobalKey();
  final _accountKey = GlobalKey();

  late String _type, _currency, _frequency;
  num? _amount;
  String? _categoryId, _accountId;
  late DateTime _start;
  bool _exclude = false;

  /// 按過存好以後，沒填的欄位才顯示提示。
  bool _tried = false;

  /// 打開或載入別人的內容時長什麼樣子，用來看有沒有改過。
  late Map<String, dynamic> _opened;

  /// 使用者看過的那一版。選過要用哪一邊之後，換成別的裝置存的。
  late Recurring? _seen = widget.existing;
  late String? _signature = widget.suggestion?.signature;

  late final _create = PlanCreate<Recurring>(
    list: listRecurring,
    idOf: (item) => item.id,
    same: sameRecurring,
    version: (item) => item.updatedAt,
  );

  bool get _isNew => widget.existing == null;
  bool get _foreign => _currency != 'TWD';
  Account? get _account => widget.refs.account(_accountId ?? '');

  bool get _feeApplies {
    final account = _account;
    return _type == 'expense' &&
        _foreign &&
        account != null &&
        account.category == 'credit_card' &&
        account.overseasFeeRate > 0;
  }

  /// 可以選的帳戶。停用的信用卡不能付款，選了也不會入帳。
  Iterable<Account> get _accounts => widget.refs.accounts.where(
    (a) => a.isActive || !(_type == 'expense' && a.category == 'credit_card'),
  );

  @override
  void initState() {
    super.initState();
    final from = widget.existing ?? widget.suggestion?.prefill;
    if (from == null) {
      _type = 'expense';
      _frequency = 'monthly';
      _start = LedgerClock.today();
      _currency = 'TWD';
      if (_accounts.firstOrNull case final first?) {
        _accountId = first.id;
        _currency = first.currency;
      }
    } else {
      _fill(from);
      if (widget.suggestion case final suggestion?) _amount = suggestion.amount;
    }
    _opened = _body();
    for (final field in [_rate, _fee, _note]) {
      field.addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  void _fill(Recurring from) {
    _type = from.expense ? 'expense' : 'income';
    _frequency = frequencies.contains(from.frequency)
        ? from.frequency
        : 'monthly';
    _start = from.start ?? LedgerClock.today();
    _currency = from.currency;
    _amount = originalAmount(from);
    // 已經不在的分類與帳戶留空，要重新選才存得起來。
    _categoryId = widget.refs.category(from.categoryId)?.id;
    _accountId = _accounts.where((a) => a.id == from.accountId).firstOrNull?.id;
    _exclude = from.excludeFromStats;
    _note.text = from.note;
    final rate = num.tryParse(from.fxRate) ?? 0;
    _rate.text = _foreign && rate > 0 && rate != 1 ? from.fxRate : '';
    _fee.text = from.fxFee > 0 ? plainNumber(from.fxFee) : '';
  }

  @override
  void dispose() {
    _rate.dispose();
    _fee.dispose();
    _note.dispose();
    super.dispose();
  }

  Map<String, dynamic> _body() {
    final rate = _rate.text.trim(), fee = _fee.text.trim();
    return {
      'type': _type,
      'amount': _amount,
      'currency': _currency,
      'categoryId': _categoryId,
      'accountId': _accountId,
      'frequency': _frequency,
      'startDate': dayText(_start),
      'note': _note.text.trim(),
      'excludeFromStats': _exclude,
      if (_foreign && rate.isNotEmpty) 'fxRate': num.tryParse(rate),
      if (_feeApplies && fee.isNotEmpty) 'fxFee': num.tryParse(fee),
    };
  }

  bool _dirty() => _body().toString() != _opened.toString();

  // ── 存檔 ───────────────────────────────────────────────────

  Future<void> _save() async {
    final wrong = [
      if (_amount == null) _amountKey,
      if (_foreign && !validRate(_rate.text.trim())) _rateKey,
      if (_feeApplies && !validFee(_fee.text.trim())) _feeKey,
      if (_categoryId == null) _categoryKey,
      if (_accountId == null) _accountKey,
    ];
    if (wrong.isNotEmpty) {
      setState(() => _tried = true);
      return reveal(wrong.first);
    }
    final body = _body();
    final name = _note.text.trim().isEmpty
        ? widget.refs.category(_categoryId!)!.name
        : _note.text.trim();
    await submit(
      () => _isNew ? _add(body) : _change(body),
      done: () =>
          trKey(_isNew ? 'uiAppPlanAdded' : 'uiAppPlanUpdated', {'name': name}),
    );
  }

  Future<PlanSaved> _add(Map<String, dynamic> body) => _create.run(
    body,
    post: () async {
      try {
        await ledger.api.createRecurring({
          ...body,
          ..._create.extra,
          'smartSuggestionSignature': ?_signature,
        });
      } on ApiException catch (error) {
        if (error.statusCode != 409 || _signature == null) rethrow;
        // 建議過期了，內容還在：再按一次就當成自己新增的。
        _signature = null;
        throw AddRefusal(trKey('uiAppPlanSuggestionOld'));
      }
    },
    put: (id) => ledger.api.updateRecurring(id, {...body, ..._create.extra}),
  );

  Future<PlanSaved> _change(Map<String, dynamic> body) => planUpdate(
    recurringTable,
    _seen!,
    body,
    onConflict: (latest) => theirs = _seen = latest,
  );

  void _useTheirs() => setState(() {
    _fill(theirs!);
    _opened = _body();
    theirs = null;
    error = null;
  });

  // ── 選擇 ───────────────────────────────────────────────────

  Future<void> _pickAmount() async {
    final value = await pickAmount(
      context,
      title: trKey('dashboardTableAmount'),
      value: _amount,
      currency: _currency,
      saveLabel: trKey('uiAppDone'),
    );
    if (value != null && mounted) setState(() => _amount = value);
  }

  Future<void> _pickCurrency() async {
    final options = {
      _currency,
      'TWD',
      for (final a in widget.refs.accounts) a.currency,
      ...planCurrencies,
    };
    final picked = await apPickOption<String>(
      context,
      title: trKey('featuresCommonCurrency'),
      value: _currency,
      options: [for (final code in options) ApOption(code, code)],
    );
    if (picked == null || picked.value == _currency || !mounted) return;
    setState(() {
      _currency = picked.value;
      _rate.clear();
      _fee.clear();
    });
  }

  Future<void> _pickCategory() async {
    final picked = await txPickCategory(
      context,
      refs: widget.refs,
      kinds: [_type],
      value: _categoryId ?? '',
    );
    if (picked != null && mounted) setState(() => _categoryId = picked.id);
  }

  Future<void> _pickAccount() async {
    final picked = await apPickOption<String>(
      context,
      title: trKey('featuresCommonAccount'),
      value: _accountId,
      options: [
        for (final a in _accounts) ApOption(a.id, a.name, detail: a.currency),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() {
      _accountId = picked.value;
      _fee.clear();
      // 已經填了金額就不換幣別，不然 390 元會變成 390 美元。
      if (_amount == null && _account!.currency != _currency) {
        _currency = _account!.currency;
        _rate.clear();
      }
    });
  }

  Future<void> _pickStart() async {
    final day = await apPickDate(
      context,
      initial: _start,
      today: LedgerClock.today(),
    );
    if (day != null && mounted) setState(() => _start = day);
  }

  // ── 畫面 ───────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final number = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    const decimal = TextInputType.numberWithOptions(decimal: true);
    final rate = num.tryParse(_rate.text.trim()) ?? 0;
    return PlanForm(
      ledgerId: ledger.id,
      title: trKey(_isNew ? 'featuresRecurringAdd' : 'featuresRecurringEdit'),
      saveLabel: saveLabel(_isNew),
      onSave: _save,
      busy: busy,
      dirty: _dirty,
      error: error,
      children: [
        if (theirs case final latest?)
          PlanConflict(
            differences: recurringDifferences(
              widget.refs,
              recurringBody(latest),
              _body(),
            ),
            onTheirs: _useTheirs,
          ),
        if (_isNew)
          ApSegmented<String>(
            options: [
              ('expense', trKey('dashboardOverviewExpense')),
              ('income', trKey('dashboardOverviewIncome')),
            ],
            value: _type,
            onChanged: (value) => setState(() {
              if (_type == value) return;
              _type = value;
              _categoryId = null;
              if (!_accounts.any((a) => a.id == _accountId)) _accountId = null;
            }),
          ),
        PlanPair(
          PlanPick(
            key: _amountKey,
            label: trKey('dashboardTableAmount'),
            value: _amount == null
                ? null
                : formatMoney(_amount!, currency: _currency),
            strong: true,
            icon: ApIcons.calculator,
            onTap: _pickAmount,
            helper: _foreign && _amount != null && rate > 0
                ? trKey('uiAppPlanAboutTwd', {
                    'amount': formatMoney((_amount! * rate).round()),
                  })
                : null,
            error: _tried && _amount == null ? trKey('uiAddNeedAmount') : null,
          ),
          PlanPick(
            label: trKey('featuresCommonCurrency'),
            value: _currency,
            onTap: _pickCurrency,
          ),
        ),
        if (_foreign)
          ApField(
            key: _rateKey,
            label: trKey('mobileDynamicExchangeRateForCurrency', {
              'currency': _currency,
            }),
            controller: _rate,
            keyboardType: decimal,
            inputFormatters: number,
            helper: trKey('featuresTransactionsFxRatePlaceholder'),
            error: _tried && !validRate(_rate.text.trim())
                ? trKey('mobileLegacyExchangeRateMustBeGreaterThan0')
                : null,
          ),
        ApField(
          label: trKey('uiAppPlanNameOptional'),
          controller: _note,
          helper: trKey('uiAppPlanNameHint'),
          textInputAction: TextInputAction.done,
        ),
        RecurringCategoryPick(
          key: _categoryKey,
          refs: widget.refs,
          id: _categoryId,
          type: _type,
          onTap: _pickCategory,
          missing: _missing(_categoryId, widget.existing?.categoryId),
        ),
        RecurringAccountPick(
          key: _accountKey,
          account: _account,
          currency: _currency,
          onTap: _pickAccount,
          missing: _missing(_accountId, widget.existing?.accountId),
        ),
        if (_feeApplies)
          ApField(
            key: _feeKey,
            label: trKey('mobileLegacyForeignTransactionFeeInTwdOptional'),
            controller: _fee,
            keyboardType: decimal,
            inputFormatters: number,
            helper: trKey('mobileDynamicCardRateAutoFee', {
              'rate': _account!.overseasFeeRate,
            }),
            error: _tried && !validFee(_fee.text.trim())
                ? trKey('uiAddFeeInvalid')
                : null,
          ),
        ApFieldFrame(
          label: trKey('featuresRecurringFrequency'),
          child: ApSegmented<String>(
            options: [for (final f in frequencies) (f, frequencyName(f))],
            value: _frequency,
            onChanged: (value) => setState(() => _frequency = value),
          ),
        ),
        PlanPick(
          label: trKey('featuresRecurringStartDate'),
          value:
              '${planDay(_start, LedgerClock.today())}（${planWeekday(_start)}）',
          icon: ApIcons.calendar,
          onTap: _pickStart,
        ),
        RecurringPreview(
          start: _start,
          frequency: _frequency,
          last: parseDay(widget.existing?.lastGenerated),
          today: LedgerClock.today(),
          paused: widget.existing?.isActive == false,
        ),
        ApCard(
          padding: EdgeInsets.zero,
          child: ApSwitchRow(
            title: trKey('featuresCommonExcludeFromStats'),
            subtitle: trKey('uiAppPlanExcludeHint'),
            value: _exclude,
            onChanged: (value) => setState(() => _exclude = value),
          ),
        ),
      ],
    );
  }

  /// 原本的已經不在時，一打開就標出來；其他情況按過存好才提示。
  bool _missing(String? now, String? before) =>
      now == null && (_tried || (before ?? '').isNotEmpty);
}
