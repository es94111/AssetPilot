import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/ledger_pin.dart';
import '../ledger_title.dart' show OtherLedgerNote;
import 'invest_models.dart';
import 'invest_text.dart';
import 'record_page.dart';
import 'record_saver.dart';

String stockTypeName(String type) => trKey(switch (type) {
  'etf' => 'featuresStocksCommonStockTypeEtf',
  'warrant' => 'featuresStocksCommonStockTypeWarrant',
  _ => 'featuresStocksCommonStockTypeStock',
});

/// 新增股票，或改名稱與類型。存好時回傳股票的識別碼。
class StockFormScreen extends StatefulWidget {
  const StockFormScreen({super.key, this.pin, this.existing});

  /// 從買賣的表單打開時，用那張表單的帳本。
  final LedgerPin? pin;
  final Holding? existing;

  @override
  State<StockFormScreen> createState() => _StockFormScreenState();
}

class _StockFormScreenState extends State<StockFormScreen> {
  late final _pin = widget.pin ?? LedgerPin();
  late final _saver = RecordSaver(_pin);
  final _api = ApiClient.instance;
  late final _symbol = TextEditingController(text: widget.existing?.symbol);
  late final _name = TextEditingController(text: widget.existing?.name);
  late String _market = widget.existing?.market ?? 'TW';
  late String _type = widget.existing?.type ?? 'stock';
  bool _namePicked = false;
  bool _typePicked = false;
  String? _problem;

  Timer? _typing;
  String _asked = '';
  List<({String symbol, String name})> _found = const [];
  bool _looking = false;

  /// 查過了，找不到這個代號。
  bool _missing = false;

  bool get _edit => widget.existing != null;
  bool get _us => _market == 'US';
  String get _code => _symbol.text.trim().toUpperCase();

  bool get _dirty => _edit
      ? _name.text.trim() != widget.existing!.name ||
            _type != widget.existing!.type
      : _code.isNotEmpty || _name.text.trim().isNotEmpty;

  @override
  void dispose() {
    _typing?.cancel();
    _symbol.dispose();
    _name.dispose();
    _saver.dispose();
    if (widget.pin == null) _pin.close();
    super.dispose();
  }

  // ── 查代號 ─────────────────────────────────────────────────

  bool get _valid => RegExp(
    _us ? r'^[A-Z][A-Z0-9.-]{0,11}$' : r'^[0-9A-Z]{1,8}$',
  ).hasMatch(_code);

  void _onSymbol(String _) {
    _typing?.cancel();
    setState(() {
      _problem = null;
      _missing = false;
      _found = const [];
      _asked = '';
      if (!_namePicked) _name.clear();
    });
    if (_code.isEmpty) return;
    _typing = Timer(const Duration(milliseconds: 400), _search);
  }

  /// 台股可以打代號或名稱；美股直接查那個代號。
  Future<void> _search() async {
    final asked = '$_market $_code';
    if (asked == _asked || _code.isEmpty) return;
    _asked = asked;
    if (_us) return _quote();
    try {
      final rows = await _api.searchTwStocks(_symbol.text.trim());
      if (!mounted || asked != _asked) return;
      final found = [
        for (final row in jsonRows(rows, (row) => row))
          (symbol: jsonText(row['symbol']), name: jsonText(row['name'])),
      ];
      final exact = found.where((s) => s.symbol == _code).firstOrNull;
      if (exact != null) return _use(exact);
      setState(() => _found = found.take(5).toList());
    } catch (_) {
      // 只是幫忙找，查不到時照樣可以自己填。
    }
    if (mounted && asked == _asked && _found.isEmpty && _valid) await _quote();
  }

  void _use(({String symbol, String name}) stock) {
    if (_symbol.text != stock.symbol) _symbol.text = stock.symbol;
    if (!_namePicked) _name.text = stock.name;
    _asked = '$_market $_code';
    setState(() => _found = const []);
    unawaited(_quote());
  }

  /// 帶出名稱與類型，使用者自己填的不會被蓋掉。
  Future<void> _quote() async {
    final asked = _asked;
    if (!_valid) return;
    setState(() => _looking = true);
    try {
      final quote = await _api.stockQuote(symbol: _code, market: _market);
      if (!mounted || asked != _asked) return;
      final found = quote['status'] == 'ok';
      setState(() {
        _missing = quote['status'] == 'not_found';
        final name = jsonText(quote['name']);
        final type = jsonText(quote['stockType']);
        if (found && !_namePicked && name.isNotEmpty) _name.text = name;
        if (found && !_typePicked && type.isNotEmpty) _type = type;
      });
    } catch (_) {
      // 查不到就由使用者自己填名稱。
    } finally {
      if (mounted && asked == _asked) setState(() => _looking = false);
    }
  }

  // ── 存檔 ───────────────────────────────────────────────────

  Future<String?> _existingId() async => Portfolio.fromJson(
    await _api.stocks(),
  ).stocks.where((s) => s.market == _market && s.symbol == _code).firstOrNull?.id;

  Future<void> _save() async {
    if (_saver.locked) return;
    if (_pin.readOnly) return _saver.say(trKey('ledgerReadOnlyNotice'));
    if (!_edit && !_valid) {
      return setState(
        () => _problem = investText(
          _code.isEmpty
              ? 'NeedSymbol'
              : _us
              ? 'UsSymbolWrong'
              : 'TwSymbolWrong',
        ),
      );
    }
    final name = _name.text.trim().isEmpty ? _code : _name.text.trim();
    if (widget.existing case final stock?) {
      final body = {
        'name': name,
        if (_type != stock.type) 'stockType': _type,
      };
      final saved = await _saver.change(
        () => _api.updateStock(stock.id, body),
        () async => Portfolio.fromJson(await _api.stocks()).stocks.any(
          (s) => s.id == stock.id && s.name == name && s.type == _type,
        ),
        before: () async {
          final now = Portfolio.fromJson(await _api.stocks()).byId[stock.id];
          return now == null
              ? null
              : now.name == stock.name && now.type == stock.type;
        },
      );
      if (saved) _done(stock.id, investText('SavedStock', {'name': name}));
      return;
    }
    // 代號相同就是同一檔，所以重做一次也不會變兩檔。
    final id = await _saver.create(
      (_) => _api.createStock({
        'market': _market,
        'symbol': _code,
        'name': name,
        'stockType': _type,
      }),
      _existingId,
    );
    if (id != null) _done(id, investText('AddedStock', {'name': name}));
  }

  void _done(String id, String message) {
    if (!mounted) return;
    unawaited(apHaptic(ApHaptic.saved));
    final navigator = Navigator.of(context);
    apClose(context, id);
    apToast(
      navigator.context,
      [message, if (!_pin.current) trKey('uiAddOtherLedger')].join('\n'),
    );
  }

  Future<void> _close() async {
    if (_saver.saving) return;
    final leave = await confirmLeave(context, _saver, dirty: _dirty);
    if (leave && mounted) Navigator.pop(context);
  }

  // ── 畫面 ───────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _saver,
    builder: (context, _) {
      final unsure = _saver.phase == SavePhase.unsure;
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_close());
        },
        child: ApScaffold(
          title: investText(_edit ? 'EditStock' : 'AddStock'),
          body: AbsorbPointer(
            absorbing: _saver.locked,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: ApLayout.form),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    MediaQuery.viewInsetsOf(context).bottom + 16,
                  ),
                  children: _fields(context),
                ),
              ),
            ),
          ),
          bottom: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OtherLedgerNote(_pin.ledgerId),
              if (_saver.notice != null)
                InvestNote(_saver.notice!, warn: true),
              ApButton(
                key: const ValueKey('stock-save'),
                label: unsure
                    ? investText('CheckAgain')
                    : trKey(_edit ? 'uiAddSaveEdit' : 'uiAddSave'),
                large: true,
                busy: _saver.saving,
                onPressed: unsure
                    ? () async {
                        final id = await _saver.recheck();
                        if (id != null) {
                          _done(
                            id,
                            investText('AddedStock', {'name': _name.text}),
                          );
                        }
                      }
                    : _save,
              ),
            ],
          ),
        ),
      );
    },
  );

  List<Widget> _fields(BuildContext context) {
    const gap = SizedBox(height: 16);
    return [
      if (!_edit) ...[
        ApSegmented<String>(
          options: [
            ('TW', trKey('featuresStocksCommonMarketTaiwan')),
            ('US', trKey('featuresStocksCommonMarketUs')),
          ],
          value: _market,
          onChanged: (market) {
            setState(() => _market = market);
            _onSymbol('');
          },
        ),
        gap,
        ApField(
          key: const ValueKey('stock-symbol'),
          label: investText(_us ? 'Symbol' : 'SymbolOrName'),
          controller: _symbol,
          hint: _us ? 'AAPL' : '2330',
          autofocus: true,
          error: _problem,
          helper: _looking
              ? trKey('featuresStocksCommonSearching')
              : _missing
              ? investText('SymbolMissing')
              : null,
          textInputAction: TextInputAction.next,
          inputFormatters: [LengthLimitingTextInputFormatter(20)],
          onChanged: _onSymbol,
        ),
        for (final stock in _found)
          ApRow(
            title: stock.name,
            subtitle: stock.symbol,
            onTap: () => _use(stock),
          ),
        gap,
      ] else
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text(
            '${trKey(_us ? 'featuresStocksCommonMarketUs' : 'featuresStocksCommonMarketTaiwan')}・${widget.existing!.symbol}',
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
        ),
      ApField(
        key: const ValueKey('stock-name'),
        label: trKey('featuresStocksCommonStockName'),
        controller: _name,
        textInputAction: TextInputAction.done,
        onChanged: (text) => _namePicked = text.trim().isNotEmpty,
      ),
      gap,
      ApSelect<String>(
        label: investText('StockType'),
        helper: investText(_edit ? 'StockTypeEditHint' : 'StockTypeHint'),
        value: _type,
        options: [
          for (final type in const ['stock', 'etf', 'warrant'])
            ApOption(type, stockTypeName(type)),
        ],
        onChanged: (type) => setState(() {
          _type = type;
          _typePicked = true;
        }),
      ),
    ];
  }
}
