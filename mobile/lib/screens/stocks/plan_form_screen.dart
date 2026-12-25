import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../add/ledger_pin.dart';
import 'exact.dart';
import 'invest_models.dart';
import 'invest_text.dart';
import 'number_input.dart';
import 'plan_text.dart';
import 'record_data.dart';
import 'record_page.dart';
import 'record_pickers.dart';
import 'record_saver.dart';
import 'recurring_plan.dart';
import 'trade_form_screen.dart';
import 'trade_summary.dart';

/// 新增或修改定期定額。存好時回傳 true。
class PlanFormScreen extends StatefulWidget {
  const PlanFormScreen({
    super.key,
    required this.stocks,
    this.stock,
    this.existing,
  });

  final List<Holding> stocks;
  final Holding? stock;
  final RecurringPlan? existing;

  @override
  State<PlanFormScreen> createState() => _PlanFormScreenState();
}

class _PlanFormScreenState extends State<PlanFormScreen> {
  final _pin = LedgerPin();
  late final _data = RecordData(_pin, stocks: widget.stocks);
  late final _saver = RecordSaver(_pin);
  final _api = ApiClient.instance;
  final _amount = NumberInput();

  late String _stockId = widget.existing?.stockId ?? widget.stock?.id ?? '';
  late PlanFrequency _frequency =
      widget.existing?.frequency ?? PlanFrequency.monthly;
  late DateTime? _picked = DateTime.tryParse(widget.existing?.startDate ?? '');
  late String _accountId = widget.existing?.accountId ?? '';
  late bool _accountPicked = widget.existing != null;
  late String _note = widget.existing?.note ?? '';
  late final String _original;
  Set<String>? _known;
  String? _wrong;

  bool get _edit => widget.existing != null;
  DateTime get _start => _picked ?? LedgerClock.today();
  Holding? get _stock => _data.stock(_stockId);
  String get _currency => _stock?.currency ?? widget.existing?.currency ?? 'TWD';

  @override
  void initState() {
    super.initState();
    _amount.fill(widget.existing?.amount);
    _followStock();
    _original = _content;
    _amount.addListener(_typed);
    _data.addListener(_onData);
    unawaited(_data.load(_stockId));
  }

  @override
  void dispose() {
    _amount.dispose();
    _saver.dispose();
    _data.dispose();
    _pin.close();
    super.dispose();
  }

  String get _content => [
    _stockId,
    _amount.amount.encode(),
    _frequency.name,
    _picked,
    if (_accountPicked) _accountId,
    _note,
  ].join('\n');

  void _typed() => setState(() => _wrong = null);
  void _followStock() => _amount.decimals = _currency == 'TWD' ? 0 : 2;

  void _onData() {
    final records = _data.recordsOf(_stockId);
    if (!_accountPicked && records != null && _data.accounts != null) {
      _accountId = _data.usualAccount([
        for (final t in records.trades)
          if (t.accountId.isNotEmpty) t.accountId,
      ]);
    }
    setState(() {});
  }

  // ── 動作 ───────────────────────────────────────────────────

  Future<void> _pickStock() async {
    final id = await pickStock(
      context,
      _data,
      current: _stockId,
      canAdd: false,
    );
    if (id == null || !mounted) return;
    setState(() {
      _stockId = id;
      _wrong = null;
      if (!_accountPicked) _accountId = '';
      _followStock();
    });
    unawaited(_data.load(id));
  }

  Future<void> _pickStart() async {
    final today = LedgerClock.today();
    final day = await apPickDate(
      context,
      initial: _start,
      last: DateTime(today.year + 5, today.month, today.day),
      today: today,
    );
    if (day != null && mounted) setState(() => _picked = day);
  }

  Future<void> _pickAccount() async {
    final accounts = _data.accounts;
    if (accounts == null) {
      if (_data.failed) unawaited(_data.load(_stockId));
      return;
    }
    final id = await pickRecordAccount(
      context,
      accounts,
      current: _accountId,
      title: investText('PaidFrom'),
    );
    if (id == null || !mounted) return;
    setState(() {
      _accountId = id;
      _accountPicked = true;
    });
  }

  Future<void> _editNote() async {
    final note = await editRecordNote(context, _note);
    if (note != null && mounted) setState(() => _note = note);
  }

  Json _body() => {
    'stockId': _stockId,
    'amount': _amount.value,
    'frequency': _frequency.name,
    'startDate': ymd(_start),
    'accountId': _accountId,
    'note': _note.trim(),
  };

  static bool _same(RecurringPlan p, Json body) =>
      p.stockId == body['stockId'] &&
      sameNumber(p.amount, body['amount'] as num) &&
      p.frequency.name == body['frequency'] &&
      p.startDate == body['startDate'] &&
      p.accountId == body['accountId'] &&
      p.note.trim() == body['note'];

  Future<List<RecurringPlan>> _plans() async =>
      jsonRows(await _api.stockRecurring(), RecurringPlan.fromJson);

  Future<void> _save() async {
    if (_saver.locked) return;
    if (_pin.readOnly) return _saver.say(trKey('ledgerReadOnlyNotice'));
    final wrong = _stockId.isEmpty
        ? 'NeedStock'
        : _amount.value == null
        ? 'NeedPlanAmount'
        : null;
    setState(() => _wrong = wrong);
    if (wrong != null) return _saver.say(investText(wrong));
    // 沒讀到帳戶時，畫面上的「不選帳戶」不是使用者選的，不能存。
    if (!_data.ready(_stockId)) {
      _saver.say(investText('LoadingRecords'), error: false);
      await _data.load(_stockId);
      if (!mounted || _saver.locked) return;
      if (!_data.ready(_stockId)) {
        return _saver.say(investText('RecordsNeeded'));
      }
    }
    final body = _body();
    if (widget.existing case final plan?) {
      final saved = await _saver.change(
        () => _api.updateStockRecurring(plan.id, body),
        () async =>
            (await _plans()).any((p) => p.id == plan.id && _same(p, body)),
        before: _unchanged,
      );
      if (saved) _done();
      return;
    }
    // 先記下原本有哪些，沒收到回應時才認得出新的那一筆。
    try {
      _known ??= {for (final p in await _pin.run(_plans)) p.id};
    } catch (_) {
      return _saver.say(investText('RecordsNeeded'));
    }
    if (!mounted || _saver.locked) return;
    final known = _known!;
    final id = await _saver.create(
      (ref) => _api.createStockRecurring({...body, 'clientRef': ref}),
      () async => (await _plans())
          .where((p) => !known.contains(p.id) && _same(p, body))
          .firstOrNull
          ?.id,
      update: (id) => _api.updateStockRecurring(id, body),
    );
    if (id != null) _done();
  }

  Future<void> _delete() async {
    final plan = widget.existing!;
    final sure = await apConfirm(
      context,
      title: investText('DeletePlan'),
      message: investText('DeletePlanHint', {
        'name': plan.name.isEmpty ? plan.symbol : plan.name,
        'amount': costText(plan.amount, plan.currency),
      }),
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!sure || !mounted) return;
    final gone = await _saver.change(
      () => _api.deleteStockRecurring(plan.id),
      () async => !(await _plans()).any((p) => p.id == plan.id),
      before: _unchanged,
    );
    if (gone && mounted) {
      leaveRecord(context, _pin, trKey('mobileLegacyDeleted'));
    }
  }

  /// 打開之後有沒有在別的地方改過。已經刪掉時是 null。
  Future<bool?> _unchanged() async {
    final plan = widget.existing!;
    final now = (await _plans()).where((p) => p.id == plan.id).firstOrNull;
    return now == null ? null : now.content == plan.content;
  }

  void _done() {
    if (!mounted) return;
    unawaited(apHaptic(ApHaptic.saved));
    leaveRecord(
      context,
      _pin,
      investText('SavedPlan', {
        'name': _stock?.name ?? widget.existing?.name ?? '',
      }),
    );
  }

  // ── 畫面 ───────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: LedgerClock.day,
    builder: (context, _, _) => RecordPage(
      saver: _saver,
      edit: _edit,
      dirty: _content != _original,
      input: _amount,
      title: RecordTitle(investText(_edit ? 'EditPlan' : 'AddPlan')),
      numbers: _numbers,
      onSave: _save,
      onFound: (_) => _done(),
      onDelete: _edit && !_pin.readOnly ? _delete : null,
      children: [
        _helper(context),
        RecordRow(
          label: investText('StartsOn'),
          value: dayText(_start, LedgerClock.today()),
          onTap: _pickStart,
        ),
        RecordRow(
          label: investText('PaidFrom'),
          value:
              _data.accounts
                  ?.where((a) => a.id == _accountId)
                  .firstOrNull
                  ?.name ??
              (_accountId.isEmpty
                  ? trKey('uiAddNoAccount')
                  : investText('OldAccount')),
          onTap: _pickAccount,
        ),
        RecordRow(
          label: trKey('featuresCommonNote'),
          value: _note.trim(),
          onTap: _editNote,
        ),
      ],
    ),
  );

  Widget _numbers(bool compact) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StockPickerLine(
          name: _stock?.name ?? widget.existing?.name ?? '',
          symbol: _stock?.symbol ?? widget.existing?.symbol ?? '',
          wrong: _wrong == 'NeedStock',
          onTap: _pickStock,
        ),
        NumberBox(
          label: investText('PlanAmount'),
          input: _amount,
          unit: _currency == 'TWD' ? '' : _currency,
          active: true,
          wrong: _wrong == 'NeedPlanAmount',
          compact: compact,
          onTap: () {},
        ),
        SizedBox(height: compact ? 6 : 12),
        ApSegmented<PlanFrequency>(
          options: [
            for (final f in PlanFrequency.values) (f, frequencyName(f)),
          ],
          value: _frequency,
          onChanged: (f) => setState(() => _frequency = f),
        ),
      ],
    ),
  );

  /// 下次什麼時候、大約買幾股；開始日在以前時先說會補買幾次。
  Widget _helper(BuildContext context) {
    final today = LedgerClock.today();
    final plan = widget.existing;
    final last = plan?.lastGenerated ?? '';
    final next = nextPlanDate(
      lastGenerated: last,
      startDate: ymd(_start),
      frequency: _frequency,
    );
    final missed = missedPeriods(
      lastGenerated: last,
      startDate: ymd(_start),
      frequency: _frequency,
      today: today,
    );
    final stock = _stock;
    final amount = _amount.value;
    final shares = stock?.price == null || amount == null
        ? null
        : Exact.of(amount) / Exact.of(stock!.price!);
    final tooSmall = shares != null && !stock!.us && !shares.floor.isPositive;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            [
              planSchedule(_frequency, _start),
              if (next != null && missed == 0)
                investText('NextOn', {'date': dayText(next, today)}),
              if (shares != null && !tooSmall && !amountsHidden.value)
                investText('AboutShares', {
                  'count': plainShares(
                    stock!.us
                        ? num.parse(shares.toNum().toStringAsFixed(4))
                        : shares.floor.toNum(),
                  ),
                }),
            ].join('・'),
            style: ApType.sub.copyWith(color: context.ap.text2),
          ),
          if (missed > 0)
            InvestNote(
              investText('WillCatchUp', {'count': missed}),
              warn: true,
            ),
          if (tooSmall)
            InvestNote(
              investText('PlanTooSmall', {
                'price': priceText(stock.price, stock.currency),
              }),
              warn: true,
            ),
        ],
      ),
    );
  }
}
