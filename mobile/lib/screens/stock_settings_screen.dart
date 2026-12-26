import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ledger_changes.dart';
import '../ledger_pages.dart';
import '../ui/ui.dart';
import 'add/ledger_pin.dart';
import 'ledger_title.dart' show OtherLedgerNote;
import 'stocks/fee_settings_form.dart';
import 'stocks/invest_actions.dart';
import 'stocks/invest_models.dart';
import 'stocks/invest_text.dart';

/// 股票設定：漲跌顏色、手續費與稅率、股票有沒有下市。
class StockSettingsScreen extends StatefulWidget {
  const StockSettingsScreen({super.key});

  @override
  State<StockSettingsScreen> createState() => _StockSettingsScreenState();
}

class _StockSettingsScreenState extends State<StockSettingsScreen> {
  final _pin = LedgerPin();
  final _form = GlobalKey<FeeSettingsFormState>();
  Json? _settings;
  List<Holding>? _stocks;
  Object? _error;
  int _request = 0;
  bool _showStatus = false;
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    ledgerRevision.addListener(_load);
    unawaited(_load());
  }

  @override
  void dispose() {
    ledgerRevision.removeListener(_load);
    _pin.close();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    if (_error != null) setState(() => _error = null);
    try {
      final (settings, stocks) = await _pin.run(
        () => (
          ApiClient.instance.stockSettings(),
          ApiClient.instance.stocks(),
        ).wait,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _settings = settings;
        _stocks = Portfolio.fromJson(stocks).stocks;
      });
    } on ParallelWaitError catch (failure) {
      if (!mounted || request != _request) return;
      final (first, second) =
          failure.errors as (AsyncError?, AsyncError?);
      setState(() => _error = (first ?? second)?.error ?? failure);
    }
  }

  Future<void> _toggle(Holding stock) async {
    if (!_busy.add(stock.id)) return;
    setState(() {});
    await setDelisted(context, stock, !stock.delisted, pin: _pin);
    if (mounted) setState(() => _busy.remove(stock.id));
  }

  Future<void> _leave() async {
    final leave =
        !(_form.currentState?.dirty ?? false) ||
        await apConfirm(
          context,
          title: trKey('uiAddDiscardTitle'),
          confirmLabel: trKey('uiAddDiscard'),
          cancelLabel: trKey('uiAddKeepEditing'),
        );
    if (leave && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(_leave());
    },
    child: KeepOpen(
      when: () => _form.currentState?.working ?? false,
      child: ApScaffold(
        title: investText('Settings'),
        body: ValueListenableBuilder(
          valueListenable: ApiClient.instance.activeLedgerReadOnlyChanges,
          builder: (context, _, _) => _body(context, _pin.readOnly),
        ),
      ),
    ),
  );

  Widget _body(BuildContext context, bool readOnly) {
    final (settings, stocks) = (_settings, _stocks);
    if (settings == null || stocks == null) {
      return _error == null
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: ApCard(child: ApSkeleton.rows(count: 6)),
            )
          : InvestErrorState(error: _error!, onRetry: _load);
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: ApLayout.form),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            ApScaffold.bottomPadding(context) +
                MediaQuery.viewInsetsOf(context).bottom,
          ),
          children: [
            OtherLedgerNote(_pin.ledgerId),
            if (readOnly) InvestNote(trKey('ledgerReadOnlyNotice')),
            // 顏色只存在這支手機，唯讀帳本也可以改。
            ApCard.rows(rows: const [ApGainColorSetting()]),
            const SizedBox(height: 12),
            FeeSettingsForm(
              key: _form,
              pin: _pin,
              initial: settings,
              readOnly: readOnly,
            ),
            const SizedBox(height: 12),
            ApCard.rows(
              dividerInset: 16,
              rows: [
                ApRow(
                  title: trKey('featuresStocksSettingsStockStatusTitle'),
                  subtitle: investText('StatusHint'),
                  trailing: Icon(
                    _showStatus ? ApIcons.chevronUp : ApIcons.chevronDown,
                    size: 18,
                    color: context.ap.text3,
                  ),
                  onTap: () => setState(() => _showStatus = !_showStatus),
                ),
                if (_showStatus)
                  for (final stock in stocks) _status(stock, readOnly),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _status(Holding stock, bool readOnly) => ApRow(
    title: stock.name,
    subtitle: [
      stock.symbol,
      stock.priced
          ? investText('PriceIs', {
              'price': priceText(stock.price, stock.currency),
            })
          : investText('NoPrice'),
      if (stock.delisted) investText('Delisted'),
    ].join('・'),
    trailing: readOnly
        ? null
        : ApButton.text(
            label: investText(stock.delisted ? 'Relist' : 'MarkDelisted'),
            busy: _busy.contains(stock.id),
            onPressed: () => _toggle(stock),
          ),
  );
}
