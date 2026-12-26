import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../add/add_layout.dart';
import '../add/add_notice.dart';
import '../add/add_types.dart';
import '../add/amount_keypad.dart';
import '../add/ledger_pin.dart';
import 'account_form.dart';
import 'account_rules.dart';
import 'account_saver.dart';
import 'accounts_store.dart';
import 'repay_form.dart';
import 'repay_parts.dart';
import 'repay_plan.dart';
import 'repay_result.dart';
import 'repay_saver.dart';

/// 記錄還款：先看欠多少，再填要還多少。只是記帳，不會真的轉帳。
///
/// 可以只還一張，也可以把同一個帳戶扣款的卡一起還，伺服器照欠款的比例分。
class RepayScreen extends StatefulWidget {
  const RepayScreen({super.key, required this.accounts, this.start});

  final List<Account> accounts;

  /// 從哪個帳戶打開的：信用卡或扣款的銀行帳戶。
  final Account? start;

  @override
  State<RepayScreen> createState() => _RepayScreenState();
}

class _RepayScreenState extends State<RepayScreen> {
  final _pin = LedgerPin();
  final form = RepayForm();
  late final _saver = RepaySaver(_pin.run);

  /// 打開時的帳戶。還款途中帳戶會重讀，選項固定不變，畫面才不會自己換。
  late var _plan = RepayPlan(widget.accounts);
  RepayTarget? _target;

  bool _sending = false;
  bool _unsure = false;
  int _request = 0;
  Object? _readError;
  String? _failure;
  RepayDone? _done;

  @override
  void initState() {
    super.initState();
    form.addListener(_onForm);
    LedgerClock.day.addListener(_onForm);
    _choose(_plan.first(widget.start));
  }

  @override
  void dispose() {
    LedgerClock.day.removeListener(_onForm);
    _pin.close();
    form.dispose();
    super.dispose();
  }

  void _onForm() {
    if (mounted) setState(() {});
  }

  /// 換要還的卡；[payer] 沒給就用平常扣款的帳戶。
  void _choose(RepayTarget? target, [Account? payer]) {
    _target = target;
    _failure = null;
    _readError = null;
    _request++;
    if (target == null) return;
    final from = payer ?? _plan.payers(target).firstOrNull;
    if (from == null) return;
    form.choose(target, from, _plan.method(target, from)!);
    unawaited(_loadDebts());
  }

  /// 問伺服器現在欠多少。信用卡還款用它算好的整數，轉帳直接看卡片的餘額。
  Future<(RepayDebts, List<Account>)> _readDebts() => _pin.run(() async {
    final api = ApiClient.instance;
    final (payer, card) = (form.payer!.id, form.target!.cards.first.id);
    final [rows, json] = await Future.wait<Object?>([
      api.accounts(),
      form.method == RepayMethod.repayment
          ? api.getRepaymentCards(payer)
          : Future.value(),
    ]);
    final accounts = parseAccounts(rows as List);
    return (
      json is Map<String, dynamic>
          ? RepayDebts.fromJson(json)
          : RepayDebts.ofCard(accounts.where((a) => a.id == card).firstOrNull),
      accounts,
    );
  });

  Future<void> _loadDebts() async {
    final request = ++_request;
    setState(() => _readError = null);
    try {
      final (debts, accounts) = await _readDebts();
      if (mounted && request == _request) form.setDebts(debts, accounts);
    } catch (error) {
      if (mounted && request == _request) {
        setState(() => _readError = error);
      }
    }
  }

  /// 送出前再問一次。別的地方剛還過的話先停下來，不會多還。
  Future<String?> _recheck() async {
    final before = form.debts!;
    final (debts, accounts) = await _readDebts();
    if (!mounted) return null;
    form.setDebts(debts, accounts);
    if (debts.sameAs(before)) return null;
    return trKey(
      debts.cards.isEmpty ? 'uiAppAccDebtCleared' : 'uiAppAccDebtChanged',
    );
  }

  void _use(RepayTarget target) {
    if (target.id != _target?.id) setState(() => _choose(target));
  }

  Future<void> _pickTarget() async {
    final picked = await apPickOption<String>(
      context,
      title: trKey('uiAppAccWhich'),
      value: _target?.id,
      options: [
        for (final target in _plan.targets)
          ApOption(
            target.id,
            targetName(target),
            detail: target.together
                ? trKey('uiAppAccSplitNote', {'bank': target.bank!.name})
                : owedWords(target.cards.single),
          ),
      ],
    );
    if (picked == null || !mounted || picked.value == _target?.id) return;
    setState(
      () => _choose(_plan.targets.firstWhere((t) => t.id == picked.value)),
    );
  }

  Future<void> _pickPayer() async {
    final payers = _plan.payers(_target!);
    final picked = await apPickOption<String>(
      context,
      title: trKey('uiAppAccPayFromAsk'),
      value: form.payer?.id,
      options: [
        for (final payer in payers)
          ApOption(
            payer.id,
            payer.name,
            detail: trKey('uiAppAccPayerHas', {
              'amount': moneyWords(payer.balance, payer.currency),
            }),
          ),
      ],
    );
    if (picked == null || !mounted || picked.value == form.payer?.id) return;
    setState(
      () => _choose(_target, payers.firstWhere((a) => a.id == picked.value)),
    );
  }

  Future<void> _pickDate() async {
    final day = await apPickDate(
      context,
      initial: form.date,
      today: LedgerClock.today(),
    );
    if (day != null && mounted) form.date = day;
  }

  /// 設定扣款帳戶。存好後重讀一次帳戶再開始。
  Future<void> _link(Account card) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AccountFormScreen(
          existing: card,
          accounts: _plan.accounts,
          pin: _pin,
        ),
      ),
    );
    if (saved != true || !mounted) return;
    try {
      final rows = parseAccounts(await _pin.run(ApiClient.instance.accounts));
      if (!mounted) return;
      setState(() {
        _plan = RepayPlan(rows);
        _choose(_plan.first(rows.where((a) => a.id == card.id).firstOrNull));
      });
    } catch (error) {
      if (mounted) {
        apToast(context, readFailure(error), kind: ApToastKind.error);
      }
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    final payer = form.payer;
    if (!_unsure) {
      if (payer == null || form.debts == null) return;
      if (!form.result.ok || form.total <= 0) {
        form.problem = AddProblem.amount;
        form.changed();
        return;
      }
      if (form.tooSmall) return;
      if (form.extra > 0 && !await _confirmExtra(payer)) return;
      if (!mounted || _sending) return;
    }
    setState(() {
      _sending = true;
      _failure = null;
    });
    final outcome = _unsure
        ? await _saver.check()
        : await _saver.send(
            RepayOrder(
              payerId: payer!.id,
              payerName: payer.name,
              currency: payer.currency,
              date: form.date,
              total: form.total,
              single: form.method == RepayMethod.transfer
                  ? form.shares.single
                  : null,
            ),
            recheck: _recheck,
          );
    if (!mounted) return;
    setState(() {
      _sending = false;
      _unsure = outcome is RepayUnsure;
      switch (outcome) {
        case RepayRecorded(:final done):
          _done = done;
        case RepayRefused(:final message):
          _failure = message;
        case RepayUnsure():
          _failure = trKey('uiAppAccRepayUnsure');
      }
    });
    if (outcome is RepayRecorded) unawaited(apHaptic(ApHaptic.saved));
    // 沒記到可能是欠款變了，重讀一次；填好的金額留著。
    if (outcome is RepayRefused) unawaited(_loadDebts());
  }

  /// 比欠款多很可能是打錯，先問清楚。
  Future<bool> _confirmExtra(Account payer) => apConfirm(
    context,
    title: trKey('uiAppAccExtraAsk', {
      'amount': moneyWords(form.extra, payer.currency),
    }),
    message: trKey('uiAppAccExtraNote'),
    confirmLabel: trKey('uiAppAccRepaySave'),
  );

  Future<void> _askLeave() async {
    if (_sending) return;
    final leave = await apConfirm(
      context,
      title: trKey('uiAppAccLeaveUnsure'),
      confirmLabel: trKey('uiAppAccLeaveYes'),
      cancelLabel: trKey('uiAppAccLeaveNo'),
    );
    if (!leave || !mounted) return;
    setState(() => _unsure = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, false);
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending && !_unsure,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(_askLeave());
    },
    child: ValueListenableBuilder<bool>(
      valueListenable: amountsHidden,
      builder: (context, _, _) => _page(context),
    ),
  );

  Widget _page(BuildContext context) {
    if (_done case final done?) return RepayResult(done: done);
    final (target, debts) = (_target, form.debts);
    final others = _plan.targets.any((t) => t.id != target?.id);
    final noPayer = target != null && _plan.payers(target).isEmpty;
    if (target == null || noPayer || (debts != null && debts.cards.isEmpty)) {
      return RepayBlocked(
        card: noPayer ? target.cards.single : null,
        cleared: _failure,
        canLink: _plan.accounts.any((a) => a.isBank),
        onLink: _link,
        onOther: others ? _pickTarget : null,
      );
    }
    final locked = _sending || _unsure;
    return AddLayout(
      tone: AddMode.create,
      ledgerId: _pin.ledgerId,
      topBar: const RepayTopBar(),
      amount: (compact) => AbsorbPointer(
        absorbing: locked,
        child: RepayAmount(form: form, compact: compact),
      ),
      content: (compact) => AbsorbPointer(
        absorbing: locked,
        child: _readError != null && debts == null
            ? ApErrorState(
                message: readFailure(_readError),
                onRetry: _loadDebts,
              )
            : RepayContent(
                form: form,
                targets: _plan.targets,
                onTarget: _use,
                onPayer: _plan.payers(target).length > 1 ? _pickPayer : null,
                onDate: _pickDate,
              ),
      ),
      notice: _failure == null
          ? null
          : NoticeBar(
              notice: AddNotice(_failure!, error: true),
              onClose: () => setState(() => _failure = null),
            ),
      keypad: (height) => _unsure
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: double.infinity,
                child: ApButton(
                  key: const ValueKey('repay-check'),
                  label: trKey('uiAppAccRepayCheck'),
                  large: true,
                  busy: _sending,
                  onPressed: _send,
                ),
              ),
            )
          : AmountKeypad(
              form: form,
              keyHeight: height,
              saveLabel: trKey('uiAppAccRepaySave'),
              busy: _sending,
              onSave: debts == null || form.tooSmall ? null : _send,
            ),
      onKey: (event) =>
          locked ? KeyEventResult.ignored : handleAmountKey(form, event),
      onEnter: _send,
    );
  }
}
