import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../add/ledger_pin.dart';
import 'invest_models.dart';
import 'invest_text.dart';
import 'number_input.dart';
import 'price_hint.dart';
import 'record_data.dart';
import 'record_page.dart';
import 'record_pickers.dart';
import 'record_saver.dart';
import 'stock_form_screen.dart';
import 'trade_form.dart';
import 'trade_summary.dart';

/// 記買進、記賣出，也用來修改。存好時回傳 true。
class TradeFormScreen extends StatefulWidget {
  const TradeFormScreen({
    super.key,
    required this.stocks,
    this.stock,
    this.existing,
    this.sell = false,
  });

  final List<Holding> stocks;
  final Holding? stock;
  final StockTrade? existing;
  final bool sell;

  @override
  State<TradeFormScreen> createState() => _TradeFormScreenState();
}

class _TradeFormScreenState extends State<TradeFormScreen> {
  final _pin = LedgerPin();
  late final _data = RecordData(_pin, stocks: widget.stocks);
  late final _saver = RecordSaver(_pin);
  late final _form = TradeForm(
    _data,
    stock: widget.stock,
    editing: widget.existing,
    sell: widget.sell,
  );
  final _api = ApiClient.instance;

  PriceHint? _hint;
  String _hintFor = '';

  @override
  void initState() {
    super.initState();
    _form.addListener(_followHint);
    LedgerClock.day.addListener(_followHint);
    unawaited(_data.load(_form.stockId));
    _followHint();
    // 一檔都沒有時，直接從加入股票開始。
    if (widget.stocks.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _pickStock());
    }
  }

  @override
  void dispose() {
    LedgerClock.day.removeListener(_followHint);
    _form.dispose();
    _saver.dispose();
    _data.dispose();
    _pin.close();
    super.dispose();
  }

  /// 換了股票或日期時，重新找建議的價格。
  void _followHint() {
    final stock = _form.stock;
    final wanted = stock == null ? '' : '${stock.id} ${_form.date}';
    if (wanted == _hintFor) return;
    _hintFor = wanted;
    _hint = null;
    if (stock == null) return;
    final day = _form.day;
    unawaited(
      _pin
          .run(() => priceHintFor(stock, day, LedgerClock.today()))
          .then((hint) {
            if (mounted && _hintFor == wanted) setState(() => _hint = hint);
          })
          // 只是建議，查不到就不顯示。
          .catchError((_) {}),
    );
  }

  // ── 動作 ───────────────────────────────────────────────────

  Future<void> _pickStock() async {
    final id = _data.stocks.isEmpty
        ? ''
        : await pickStock(context, _data, current: _form.stockId);
    if (id == null || !mounted) return;
    if (id.isNotEmpty) return _useStock(id);
    final added = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => StockFormScreen(pin: _pin),
      ),
    );
    if (added == null || !mounted) return;
    await _data.reloadStocks();
    if (mounted && _data.stock(added) != null) _useStock(added);
  }

  void _useStock(String id) {
    _form.setStock(id);
    unawaited(_data.load(id));
  }

  Future<void> _pickDate() async {
    final day = await pickPastDay(context, _form.day);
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
      title: trKey('featuresCommonAccount'),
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
    if (problem == TradeProblem.records) {
      // 沒讀到紀錄就不知道有幾股可以賣，也分不出有沒有重複。
      _saver.say(investText('LoadingRecords'), error: false);
      await _data.load(_form.stockId);
      if (!mounted || _saver.locked) return;
      problem = _form.check();
      if (problem == TradeProblem.records) {
        return _saver.say(investText('RecordsNeeded'));
      }
    }
    if (problem != null) {
      return _saver.say(
        investText(switch (problem) {
          TradeProblem.stock => 'NeedStock',
          TradeProblem.shares => 'NeedShares',
          TradeProblem.price => 'NeedPrice',
          TradeProblem.fee => 'FeeInvalid',
          TradeProblem.tax => 'TaxInvalid',
          _ => (_form.sellable ?? 0) > 0 ? 'TooMany' : 'NothingToSell',
        }, {'count': plainShares(_form.sellable ?? 0)}),
      );
    }
    final body = _form.body();
    if (_form.editing case final t?) {
      final saved = await _saver.change(
        () => _api.updateStockTransaction(t.id, body),
        () async => (await _data.freshTrades(
          t.stockId,
        )).any((row) => row.id == t.id && TradeForm.same(row, body)),
        before: _unchanged,
      );
      if (saved) _done();
      return;
    }
    final known = _form.known;
    final id = await _saver.create(
      (ref) => _api.createStockTransaction({...body, 'clientRef': ref}),
      () => _form.find(body, known),
      update: (id) => _api.updateStockTransaction(id, body),
    );
    if (id != null) _done();
  }

  Future<void> _delete() async {
    final t = widget.existing!;
    final sure = await apConfirm(
      context,
      title: investText(t.sell ? 'DeleteSell' : 'DeleteBuy'),
      message: investText('DeleteTradeHint', {
        'name': t.name.isEmpty ? _form.stock?.name ?? t.symbol : t.name,
        'date': shortDay(t.day, LedgerClock.today()),
        'count': plainShares(t.shares),
        'price': priceText(t.price, t.currency),
      }),
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!sure || !mounted) return;
    final gone = await _saver.change(
      () => _api.deleteStockTransaction(t.id),
      () async => !(await _data.freshTrades(
        t.stockId,
      )).any((row) => row.id == t.id),
      before: _unchanged,
    );
    if (gone) _leave(trKey('mobileLegacyDeleted'));
  }

  /// 打開之後有沒有在別的地方改過。已經刪掉時是 null。
  Future<bool?> _unchanged() async {
    final t = widget.existing!;
    final now = (await _data.freshTrades(
      t.stockId,
    )).where((row) => row.id == t.id).firstOrNull;
    return now == null ? null : now.content == t.content;
  }

  void _done() {
    unawaited(apHaptic(ApHaptic.saved));
    final form = _form;
    if (form.isEdit) {
      return _leave(
        investText('SavedEdit', {
          'name': form.stock?.name ?? widget.existing!.name,
        }),
      );
    }
    _leave(
      investText(form.sell ? 'SavedSell' : 'SavedBuy', {
        'name': form.stock?.name ?? '',
        'count': sharesText(form.shares.value ?? 0),
      }),
    );
  }

  void _leave(String message) {
    if (!mounted) return;
    leaveRecord(context, _pin, message);
  }

  // ── 畫面 ───────────────────────────────────────────────────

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
        title: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.6,
              child: ApSegmented<bool>(
                options: [
                  (false, investText('Buy')),
                  (true, investText('Sell')),
                ],
                value: form.sell,
                onChanged: form.setSell,
              ),
            ),
          ),
        ),
        numbers: _numbers,
        onSave: _save,
        onFound: (_) => _done(),
        onDelete: edit && !_pin.readOnly ? _delete : null,
        children: [
          _hints(),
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
          TradeSummary(form: form),
          ..._details(context),
        ],
      );
    },
  );

  Widget _numbers(bool compact) {
    final form = _form;
    final stock = form.stock;
    Widget box(NumberInput input, String label, String unit, Set<Object> on) =>
        Expanded(
          child: NumberBox(
            label: investText(label),
            input: input,
            unit: unit,
            active: form.active == input,
            wrong: on.contains(form.problem),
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
            wrong: form.problem == TradeProblem.stock,
            onTap: form.isEdit || _saver.tied ? null : _pickStock,
          ),
          Row(
            children: [
              box(form.shares, 'ShareCount', investText('ShareUnit'), {
                TradeProblem.shares,
                TradeProblem.tooMany,
              }),
              const SizedBox(width: 8),
              box(
                form.price,
                'PriceEach',
                form.currency == 'TWD' ? '' : form.currency,
                {TradeProblem.price},
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 按了才帶入的建議：一張、全部、那天的股價。
  Widget _hints() {
    final form = _form;
    final most = form.sellable;
    final hint = _hint;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (form.sell && most != null && most > 0) ...[
            Text(
              investText(form.limitedLater ? 'CanSellLater' : 'CanSell', {
                'count': sharesText(most),
              }),
              style: ApType.sub.copyWith(color: context.ap.text2),
            ),
            ApChip(
              key: const ValueKey('trade-all'),
              label: investText('SellAll'),
              onTap: () => form
                ..activate(form.shares)
                ..shares.fill(most),
            ),
          ],
          if (!form.sell && !form.us)
            ApChip(
              key: const ValueKey('trade-lot'),
              label: investText('OneLot'),
              onTap: () => form
                ..activate(form.shares)
                ..shares.fill(1000),
            ),
          if (hint != null)
            ApChip(
              key: const ValueKey('trade-price'),
              label: hint.date == null
                  ? investText('UsePrice', {
                      'price': priceText(hint.price, form.currency),
                    })
                  : investText('CloseOn', {
                      'date': quoteDay(hint.date!, LedgerClock.today()),
                      'price': priceText(hint.price, form.currency),
                    }),
              onTap: () => form
                ..activate(form.price)
                ..price.fill(hint.price),
            ),
        ],
      ),
    );
  }

  List<Widget> _details(BuildContext context) {
    final form = _form;
    RecordRow cost(
      String label,
      NumberInput input,
      num? auto,
      TradeProblem problem,
    ) => RecordRow(
      label: investText(label),
      value: input.isEmpty
          ? auto == null
                ? investText('AutoLater')
                : costText(auto, form.currency)
          : input.amount.display(input.decimals),
      hint: input.isEmpty && auto != null ? investText('Auto') : null,
      active: form.active == input,
      wrong: form.problem == problem,
      onTap: () => form.activate(input),
      action: input.isEmpty ? null : investText('BackToAuto'),
      onAction: input.clearAmount,
    );
    return [
      RecordRow(
        label: trKey('dashboardTableDate'),
        value: dayText(form.day, LedgerClock.today()),
        onTap: _pickDate,
      ),
      cost('Fee', form.fee, form.autoFee, TradeProblem.fee),
      if (form.sell) cost('Tax', form.tax, form.autoTax, TradeProblem.tax),
      RecordRow(
        label: trKey('featuresCommonAccount'),
        value: form.account?.name ??
            (form.accountId.isEmpty
                ? trKey('uiAddNoAccount')
                : investText('OldAccount')),
        onTap: _pickAccount,
      ),
      if (form.canDayTrade)
        ApSwitchRow(
          title: investText('DayTrade'),
          subtitle: investText('DayTradeHint'),
          value: form.dayTrade,
          onChanged: form.setDayTrade,
        ),
      RecordRow(
        label: trKey('featuresCommonNote'),
        value: form.note.trim(),
        onTap: _editNote,
      ),
    ];
  }
}

/// 存好或刪掉之後回到原本的畫面，再說結果。
void leaveRecord(BuildContext context, LedgerPin pin, String message) {
  final navigator = Navigator.of(context);
  apClose(context, true);
  apToast(
    navigator.context,
    [message, if (!pin.current) trKey('uiAddOtherLedger')].join('\n'),
  );
}
