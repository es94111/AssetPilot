import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../add/ledger_pin.dart';
import 'dividend_form.dart';
import 'invest_models.dart';
import 'invest_text.dart';
import 'number_input.dart';
import 'record_data.dart';
import 'record_page.dart';
import 'record_pickers.dart';
import 'record_saver.dart';
import 'trade_form_screen.dart';
import 'trade_summary.dart';

/// 記股利，也用來修改。存好時回傳 true。
class DividendFormScreen extends StatefulWidget {
  const DividendFormScreen({
    super.key,
    required this.stocks,
    this.stock,
    this.existing,
  });

  final List<Holding> stocks;
  final Holding? stock;
  final StockDividend? existing;

  @override
  State<DividendFormScreen> createState() => _DividendFormScreenState();
}

class _DividendFormScreenState extends State<DividendFormScreen> {
  final _pin = LedgerPin();
  late final _data = RecordData(_pin, stocks: widget.stocks);
  late final _saver = RecordSaver(_pin);
  late final _form = DividendForm(
    _data,
    stock: widget.stock,
    editing: widget.existing,
  );
  final _api = ApiClient.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_data.load(_form.stockId));
  }

  @override
  void dispose() {
    _form.dispose();
    _saver.dispose();
    _data.dispose();
    _pin.close();
    super.dispose();
  }

  Future<void> _pickStock() async {
    final id = await pickStock(
      context,
      _data,
      current: _form.stockId,
      canAdd: false,
    );
    if (id == null) return;
    _form.setStock(id);
    unawaited(_data.load(id));
  }

  /// 已經公告、還沒發的也可以先記。
  Future<void> _pickDate() async {
    final today = LedgerClock.today();
    final day = await apPickDate(
      context,
      initial: _form.day,
      last: DateTime(today.year + 1, today.month, today.day),
      today: today,
    );
    if (day != null) _form.setDate(day);
  }

  Future<void> _pickAccount() async {
    final accounts = _data.accounts;
    if (accounts == null) {
      if (_data.failed) unawaited(_data.load(_form.stockId));
      return;
    }
    final id = await pickRecordAccount(
      context,
      accounts,
      current: _form.accountId,
      title: investText('PaidInto'),
      optional: _form.cash.isEmpty,
    );
    if (id != null) _form.setAccount(id);
  }

  Future<void> _editNote() async {
    final note = await editRecordNote(context, _form.note);
    if (note != null) _form.setNote(note);
  }

  Future<void> _save() async {
    if (_saver.locked) return;
    if (_pin.readOnly) return _saver.say(trKey('ledgerReadOnlyNotice'));
    var problem = _form.check();
    if (problem == DividendProblem.records) {
      _saver.say(investText('LoadingRecords'), error: false);
      await _data.load(_form.stockId);
      if (!mounted || _saver.locked) return;
      problem = _form.check();
    }
    if (problem != null) {
      return _saver.say(
        investText(switch (problem) {
          DividendProblem.stock => 'NeedStock',
          DividendProblem.amount => 'NeedDividend',
          DividendProblem.account => 'NeedPaidInto',
          DividendProblem.reinvest => 'NeedReinvest',
          DividendProblem.records => 'RecordsNeeded',
        }),
      );
    }
    final body = _form.body();
    if (_form.editing case final d?) {
      final saved = await _saver.change(
        () => _api.updateStockDividend(d.id, body),
        () async => (await _data.freshDividends(
          d.stockId,
        )).any((row) => row.id == d.id && DividendForm.same(row, body)),
        before: _unchanged,
      );
      if (saved) _done();
      return;
    }
    final known = _form.known;
    final id = await _saver.create(
      (ref) => _api.createStockDividend({...body, 'clientRef': ref}),
      () => _form.find(body, known),
      update: (id) => _api.updateStockDividend(id, body),
    );
    if (id != null) _done();
  }

  Future<void> _delete() async {
    final d = widget.existing!;
    final gifts = d.shares > 0 || d.reinvest;
    final sure = await apConfirm(
      context,
      title: investText('DeleteDividend'),
      message: investText(
        gifts ? 'DeleteDividendGiftHint' : 'DeleteDividendHint',
        {
          'name': d.name.isEmpty ? d.symbol : d.name,
          'date': shortDay(d.day, LedgerClock.today()),
          'amount': d.cash > 0
              ? costText(d.cash, d.currency)
              : investText('Shares', {'count': plainShares(d.shares)}),
        },
      ),
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!sure || !mounted) return;
    final gone = await _saver.change(
      () => _api.deleteStockDividend(d.id),
      () async => !(await _data.freshDividends(
        d.stockId,
      )).any((row) => row.id == d.id),
      before: _unchanged,
    );
    if (gone && mounted) {
      leaveRecord(context, _pin, trKey('mobileLegacyDeleted'));
    }
  }

  /// 打開之後有沒有在別的地方改過。已經刪掉時是 null。
  Future<bool?> _unchanged() async {
    final d = widget.existing!;
    final now = (await _data.freshDividends(
      d.stockId,
    )).where((row) => row.id == d.id).firstOrNull;
    return now == null ? null : now.content == d.content;
  }

  void _done() {
    if (!mounted) return;
    unawaited(apHaptic(ApHaptic.saved));
    leaveRecord(
      context,
      _pin,
      investText(_form.isEdit ? 'SavedEdit' : 'SavedDividend', {
        'name': _form.stock?.name ?? widget.existing?.name ?? '',
      }),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_form, _data, LedgerClock.day]),
    builder: (context, _) {
      final form = _form;
      final edit = form.isEdit;
      return RecordPage(
        saver: _saver,
        edit: edit,
        dirty: form.dirty,
        input: form.active,
        title: RecordTitle(
          investText(edit ? 'EditDividend' : 'RecordDividend'),
        ),
        numbers: _numbers,
        onSave: _save,
        onFound: (_) => _done(),
        onDelete: edit && !_pin.readOnly ? _delete : null,
        children: [
          if (_data.failed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: InvestNote(
                investText('FormLoadFailed'),
                icon: ApIcons.cloudOff,
                action: trKey('uiAppRetry'),
                onAction: () => _data.load(form.stockId),
              ),
            ),
          _helper(context),
          ..._details(),
        ],
      );
    },
  );

  Widget _numbers(bool compact) {
    final form = _form;
    final stock = form.stock;
    final wrong = form.problem == DividendProblem.amount;
    Widget box(NumberInput input, String label, String unit) => Expanded(
      child: NumberBox(
        label: investText(label),
        input: input,
        unit: unit,
        active: form.active == input,
        wrong: wrong,
        compact: compact,
        onTap: () => form.activate(input),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StockPickerLine(
            name: stock?.name ?? widget.existing?.name ?? '',
            symbol: stock?.symbol ?? widget.existing?.symbol ?? '',
            wrong: form.problem == DividendProblem.stock,
            onTap: form.isEdit || _saver.tied ? null : _pickStock,
          ),
          Row(
            children: [
              box(
                form.cash,
                'CashDividend',
                form.currency == 'TWD' ? '' : form.currency,
              ),
              const SizedBox(width: 8),
              box(form.shares, 'GiftShares', investText('ShareUnit')),
            ],
          ),
        ],
      ),
    );
  }

  /// 那天有幾股、每股大約多少，用來核對有沒有打錯。
  Widget _helper(BuildContext context) {
    final form = _form;
    final held = form.heldShares;
    final each = form.perShare;
    final text = [
      if (held != null) investText('HeldThen', {'count': sharesText(held)}),
      if (each != null && !amountsHidden.value)
        form.currency == 'TWD'
            ? investText('PerShare', {'amount': formatPrice(each)})
            : investText('PerShareIn', {
                'amount': priceText(each, form.currency),
              }),
    ].join('・');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(
        text.isEmpty ? investText('CashTotalHint') : text,
        style: ApType.sub.copyWith(color: context.ap.text2),
      ),
    );
  }

  List<Widget> _details() {
    final form = _form;
    RecordRow number(String label, NumberInput input) => RecordRow(
      label: investText(label),
      value: input.isEmpty
          ? investText('NotFilled')
          : input.amount.display(input.decimals),
      active: form.active == input,
      wrong: form.problem == DividendProblem.reinvest,
      onTap: () => form.activate(input),
    );
    return [
      RecordRow(
        label: investText('PaidOn'),
        value: dayText(form.day, LedgerClock.today()),
        hint: form.waiting ? investText('Waiting') : null,
        onTap: _pickDate,
      ),
      RecordRow(
        label: investText('PaidInto'),
        value:
            form.account?.name ??
            (form.accountId.isEmpty
                ? trKey('uiAddPickAccount')
                : investText('OldAccount')),
        wrong: form.problem == DividendProblem.account,
        onTap: _pickAccount,
      ),
      RecordRow(
        label: trKey('featuresCommonNote'),
        value: form.note.trim(),
        onTap: _editNote,
      ),
      if (!form.cash.isEmpty || form.reinvest)
        ApSwitchRow(
          title: investText('Reinvest'),
          subtitle: investText('ReinvestHint'),
          value: form.reinvest,
          onChanged: form.setReinvest,
        ),
      if (form.reinvest) ...[
        number('ReinvestShares', form.reinvestShares),
        number('ReinvestPrice', form.reinvestPrice),
      ],
    ];
  }
}
