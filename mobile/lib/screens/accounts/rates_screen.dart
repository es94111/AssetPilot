import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ledger_pages.dart';
import '../../models.dart';
import '../../offline/connectivity_service.dart';
import '../../ui/ui.dart';
import '../add/ledger_pin.dart';
import '../add/plain_error.dart';
import '../ledger_title.dart' show OtherLedgerNote;
import 'account_fields.dart';
import 'account_rules.dart';
import 'account_saver.dart';
import 'accounts_store.dart';
import 'rate_sheet.dart';

/// 匯率：1 塊外幣換多少台幣。總資產與「約當台幣」都用這裡的數字。
class RatesScreen extends StatefulWidget {
  const RatesScreen({super.key, required this.store});

  /// 看有帳戶用到哪些外幣，還沒有匯率的排在最前面提醒。
  final AccountsStore store;

  @override
  State<RatesScreen> createState() => _RatesScreenState();
}

class _RatesScreenState extends State<RatesScreen> {
  final _pin = LedgerPin();
  final _api = ApiClient.instance;
  final _online = ConnectivityService.instance.isOnline;

  Map<String, num>? _rates;
  bool _auto = false, _shared = false;
  DateTime? _synced;
  Object? _error;
  bool _busy = false;

  /// 正在打一種幣別的匯率。打完是這一頁存的，所以不能先關掉。
  bool _typing = false;
  int _request = 0;

  Set<String> get _used => {
    for (final account in widget.store.accounts ?? const <Account>[])
      if (account.isForeign) account.currency.toUpperCase(),
  };

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onStore);
    _online.addListener(_catchUp);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStore);
    _online.removeListener(_catchUp);
    _pin.close();
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  void _catchUp() {
    if (_online.value && _error != null) unawaited(_load());
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final json = await _pin.run(_api.exchangeRateBook);
      if (mounted && request == _request) setState(() => _apply(json));
    } catch (error) {
      if (mounted && request == _request) setState(() => _error = error);
    }
  }

  void _apply(Map<String, dynamic> json) {
    _rates = {
      for (final row in (json['rates'] as List).whereType<Map>())
        if (row['rateToTwd'] case final num rate
            when '${row['currency']}'.toUpperCase() != 'TWD')
          '${row['currency']}'.toUpperCase(): rate,
    };
    final settings = json['settings'] as Map? ?? const {};
    _auto = settings['autoUpdate'] == true;
    _shared = settings['sharedLedger'] == true;
    final at = settings['lastSyncedAt'];
    _synced = at is num && at > 0
        ? DateTime.fromMillisecondsSinceEpoch(at.toInt(), isUtc: true)
        : null;
    _error = null;
  }

  /// 送出修改，不管結果如何都重讀一次，畫面才和帳上一樣。
  Future<bool> _send(Future<void> Function() request, String? done) async {
    if (_busy) return false;
    setState(() => _busy = true);
    var ok = false;
    try {
      await _pin.run(request);
      ok = true;
      if (done != null && mounted) apToast(context, done);
    } catch (error) {
      if (mounted) {
        apToast(
          context,
          outcomeUnknown(error) ? trKey('uiAppAccUnsure') : plainError(error),
          kind: ApToastKind.error,
        );
      }
    }
    await _load();
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  Future<void> _sync() => _send(() async {
    final json = await _api.refreshExchangeRates([
      ...{...?_rates?.keys, ..._used},
    ]);
    // 有些幣別抓不到，伺服器會在訊息裡說是哪些。
    final message = '${json['message'] ?? ''}';
    if (mounted) {
      apToast(
        context,
        message.isEmpty ? trKey('uiAppAccRatesSynced') : message,
      );
    }
  }, null);

  Future<void> _edit([String? currency]) async {
    _typing = true;
    final change = await showRateSheet(
      context,
      currency: currency,
      rate: _rates?[currency],
      taken: {...?_rates?.keys},
    );
    _typing = false;
    if (change == null || !mounted) return;
    final (code, rate) = change;
    if (rate == null) return _delete(code);
    await _send(
      () => _api.setExchangeRate(code, rate),
      trKey('uiAppAccRateSaved', {'currency': code}),
    );
  }

  Future<void> _delete(String code) async {
    final sure = await apConfirm(
      context,
      title: trKey('uiAppAccRateDeleteAsk', {'currency': code}),
      message: trKey(
        _used.contains(code)
            ? 'uiAppAccRateDeleteUsed'
            : 'uiAppAccRateDeleteNote',
        {'currency': code},
      ),
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!sure || !mounted) return;
    await _send(
      () => _api.deleteExchangeRate(code),
      trKey('uiAppAccRateDeleted', {'currency': code}),
    );
  }

  @override
  Widget build(BuildContext context) => KeepOpen(
    when: () => _typing || _busy,
    child: ApScaffold(
      title: trKey('uiAppAccRates'),
      body: Builder(
        builder: (context) => ApRefresh(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              ApScaffold.bottomPadding(context),
            ),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OtherLedgerNote(_pin.ledgerId),
                      ..._content(context),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  List<Widget> _content(BuildContext context) {
    final p = context.ap;
    final rates = _rates;
    if (rates == null) {
      return [
        if (_error != null)
          ApErrorState(message: readFailure(_error), onRetry: _load)
        else
          ApCard(padding: EdgeInsets.zero, child: ApSkeleton.rows()),
      ];
    }
    final canWrite = !_pin.readOnly;
    final unset = [
      for (final code in _used)
        if (!rates.containsKey(code)) code,
    ];
    return [
      if (_error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            readFailure(_error),
            style: ApType.body.copyWith(color: p.warn),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        child: Text(
          trKey('uiAppAccRatesIntro'),
          style: ApType.body.copyWith(color: p.text2),
        ),
      ),
      if (rates.isEmpty && unset.isEmpty)
        ApCard(
          child: Text(
            trKey('uiAppAccRatesEmpty'),
            style: ApType.body.copyWith(color: p.text2),
          ),
        )
      else
        ApCard.rows(
          dividerInset: 16,
          rows: [
            for (final code in unset)
              ApRow(
                title: currencyName(code),
                // 常見的幣別伺服器有內建的匯率，沒設定也算得出來。
                amount: widget.store.missingRates?.contains(code) == true
                    ? Text(
                        trKey('uiAppAccNoRate'),
                        style: ApType.row.copyWith(color: p.warn),
                      )
                    : Text(
                        trKey('uiAppAccRateBuiltIn'),
                        style: ApType.body.copyWith(color: p.text2),
                      ),
                chevron: canWrite,
                onTap: canWrite && !_busy ? () => _edit(code) : null,
              ),
            for (final MapEntry(:key, :value) in rates.entries)
              ApRow(
                title: currencyName(key),
                amount: Text(rateText(value)),
                chevron: canWrite,
                onTap: canWrite && !_busy ? () => _edit(key) : null,
              ),
          ],
        ),
      if (canWrite) ...[
        const SizedBox(height: 4),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ApButton.text(
            icon: ApIcons.plus,
            label: trKey('uiAppAccRateAdd'),
            onPressed: _busy ? null : _edit,
          ),
        ),
        const SizedBox(height: 12),
        ApCard.rows(
          dividerInset: 16,
          rows: [
            // 共享帳本的匯率跟著擁有者，不能在這裡改。
            if (!_shared)
              ApSwitchRow(
                title: trKey('uiAppAccRatesAuto'),
                subtitle: trKey('uiAccountsRatesAutoHint'),
                value: _auto,
                onChanged: _busy
                    ? null
                    : (on) =>
                          _send(() => _api.setExchangeRateAutoUpdate(on), null),
              ),
            ApRow(
              title: trKey('uiAppAccRatesSync'),
              subtitle: _syncedText(),
              trailing: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : Icon(ApIcons.refreshCw, size: 20, color: p.text2),
              onTap: _busy ? null : _sync,
            ),
          ],
        ),
      ],
    ];
  }

  String _syncedText() {
    final at = _synced;
    if (at == null) return trKey('uiAppAccNeverSynced');
    final local = LedgerClock.at(at);
    return trKey('uiAppAccSynced', {
      'time':
          '${monthDay(local)} '
          '${local.hour}:${local.minute.toString().padLeft(2, '0')}',
    });
  }
}
