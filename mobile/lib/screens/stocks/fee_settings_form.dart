import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/ledger_pin.dart';
import 'exact.dart';
import 'invest_models.dart';
import 'invest_text.dart';
import 'record_saver.dart';
import 'trade_math.dart';

/// 一格設定：伺服器的名稱、畫面上的倍數與上限。
class _Entry {
  _Entry(this.key, this.label, {this.scale = 1, required this.most, this.unit});

  final String key, label;

  /// 比率用 % 寫（× 100），折扣用「折」寫（× 10）。
  final int scale;

  /// 畫面上最多可以填多少。
  final num most;
  final String? unit;
  final text = TextEditingController();
  String? error;

  bool get whole => scale == 1;

  void read(Json settings) {
    final value = Exact.tryParse(jsonText(settings[key]));
    text.text = value == null ? '' : (value * Exact.of(scale)).toString();
  }

  /// 伺服器要的數字，不對時是 null。
  num? get value {
    final typed = Exact.tryParse(text.text.trim());
    if (typed == null || typed.isNegative || typed > Exact.of(most)) {
      return null;
    }
    if (whole && typed != typed.floor) return null;
    return (typed / Exact.of(scale)).toNum();
  }
}

/// 手續費與交易稅率。
class FeeSettingsForm extends StatefulWidget {
  const FeeSettingsForm({
    super.key,
    required this.pin,
    required this.initial,
    required this.readOnly,
  });

  /// 設定頁打開時的帳本。
  final LedgerPin pin;
  final Json initial;
  final bool readOnly;

  @override
  State<FeeSettingsForm> createState() => FeeSettingsFormState();
}

class FeeSettingsFormState extends State<FeeSettingsForm> {
  late final _saver = RecordSaver(widget.pin);
  final _fees = [
    _Entry('feeRate', 'FeeRate', scale: 100, most: 2, unit: '%'),
    _Entry('feeDiscount', 'FeeDiscount', scale: 10, most: 10, unit: 'ZheUnit'),
    _Entry('feeMinLot', 'FeeMinLot', most: 1000, unit: 'YuanUnit'),
    _Entry('feeMinOdd', 'FeeMinOdd', most: 1000, unit: 'YuanUnit'),
  ];
  final _taxes = [
    _Entry('sellTaxRateStock', 'TaxStock', scale: 100, most: 2, unit: '%'),
    _Entry('sellTaxRateEtf', 'TaxEtf', scale: 100, most: 2, unit: '%'),
    _Entry('sellTaxRateWarrant', 'TaxWarrant', scale: 100, most: 2, unit: '%'),
    _Entry('sellTaxMin', 'TaxMin', most: 100, unit: 'YuanUnit'),
  ];
  late String _saved;

  List<_Entry> get _all => [..._fees, ..._taxes];
  String get _content => [for (final e in _all) e.text.text.trim()].join('\n');

  /// 改過還沒存。
  bool get dirty => _content != _saved;

  /// 改過，或正在存。
  bool get working => dirty || _saver.locked;

  @override
  void initState() {
    super.initState();
    _read(widget.initial);
  }

  @override
  void didUpdateWidget(FeeSettingsForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 正在改的內容不能被重新讀到的蓋掉。
    if (oldWidget.initial != widget.initial && !dirty && !_saver.locked) {
      _read(widget.initial);
    }
  }

  void _read(Json settings) {
    for (final e in _all) {
      e.read(settings);
    }
    _saved = _content;
  }

  @override
  void dispose() {
    for (final e in _all) {
      e.text.dispose();
    }
    _saver.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saver.locked) return;
    setState(() {
      for (final e in _all) {
        // 手續費率與折扣是 0 時伺服器不接受。
        final positive = e.key == 'feeRate' || e.key == 'feeDiscount';
        final value = e.value;
        e.error = value == null || positive && value == 0
            ? investText(
                positive
                    ? 'SettingPositive'
                    : e.whole
                    ? 'SettingWhole'
                    : 'SettingRange',
                {'most': e.most},
              )
            : null;
      }
    });
    if (_all.any((e) => e.error != null)) return;
    final body = {for (final e in _all) e.key: e.value!};
    final saved = await _saver.change(
      () => ApiClient.instance.updateStockSettings(body),
      () async {
        final now = await ApiClient.instance.stockSettings();
        return body.entries.every(
          (e) => (jsonNumber(now[e.key]) ?? -1) == e.value,
        );
      },
    );
    if (!saved || !mounted) return;
    unawaited(apHaptic(ApHaptic.saved));
    setState(() => _saved = _content);
    apToast(context, investText('SettingsSaved'));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _saver,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _section('FeeTitle', _fees),
        const SizedBox(height: 12),
        _section('TaxTitle', _taxes),
        _example(context),
        if (_saver.notice != null) InvestNote(_saver.notice!, warn: true),
        if (!widget.readOnly)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ApButton(
              key: const ValueKey('settings-save'),
              label: trKey('uiAddSaveEdit'),
              large: true,
              busy: _saver.saving,
              onPressed: dirty ? _save : null,
            ),
          ),
      ],
    ),
  );

  Widget _section(String title, List<_Entry> entries) => ApCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(investText(title), style: ApType.section),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            // 字放大或很窄時一排一個。
            final wide =
                box.maxWidth >= 300 &&
                MediaQuery.textScalerOf(context).scale(10) < 14;
            final width = wide
                ? ((box.maxWidth - 12) / 2).floorToDouble()
                : box.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 14,
              children: [
                for (final e in entries)
                  SizedBox(
                    width: width,
                    child: ApField(
                      label: investText(e.label),
                      controller: e.text,
                      error: e.error,
                      enabled: !widget.readOnly && !_saver.locked,
                      keyboardType: TextInputType.numberWithOptions(
                        decimal: !e.whole,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp('[0-9.]')),
                        LengthLimitingTextInputFormatter(10),
                      ],
                      suffix: Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: Center(
                          widthFactor: 1,
                          child: Text(
                            e.unit == '%' ? '%' : investText(e.unit!),
                            style: ApType.body.copyWith(
                              color: context.ap.text2,
                            ),
                          ),
                        ),
                      ),
                      onChanged: (_) => setState(() => e.error = null),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  /// 用現在填的費率算一筆十萬元的，看得出有沒有填錯位數。
  Widget _example(BuildContext context) {
    final values = {for (final e in _all) e.key: e.value};
    if (values.values.contains(null)) return const SizedBox(height: 8);
    final settings = FeeSettings.fromJson(values);
    final (shares, price) = (Exact.of(1000), Exact.hundred);
    final stock = Holding.fromJson(const {
      'market': 'TW',
      'stockType': 'stock',
      'symbol': '2330',
    });
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: InvestNote(
        investText('FeeExample', {
          'fee': formatMoney(settings.fee(shares, price, us: false).toNum()),
          'tax': formatMoney(
            settings
                .tax(shares, price, stock: stock, date: '2026-01-02')
                .toNum(),
          ),
        }),
      ),
    );
  }
}
