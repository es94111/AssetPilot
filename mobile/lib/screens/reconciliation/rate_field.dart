import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';

/// 外幣換台幣的匯率，每種幣別各記各的。
class RateController {
  final _text = TextEditingController();
  String _currency = '';
  final _rates = <String, String>{};

  void dispose() => _text.dispose();

  void type(String currency, String rate) => _rates[currency] = rate;

  /// 填好的匯率，沒有填或不是大於 0 的數字時是 null。
  num? valueOf(String currency) {
    final rate = num.tryParse(_rates[currency] ?? '');
    return rate != null && rate.isFinite && rate > 0 ? rate : null;
  }

  void _show(String currency) {
    _currency = currency;
    _text.text = _rates[currency] ?? '';
  }
}

/// 匯率欄。先用帳本存的，沒有再去抓；都沒有就留空請人填，不會默默用 1 比 1。
class RateField extends StatefulWidget {
  const RateField({
    super.key,
    required this.controller,
    required this.ledgerId,
    required this.currency,
    required this.amount,
    required this.tried,
  });

  final RateController controller;
  final String ledgerId, currency;

  /// 外幣的金額，用來算約多少台幣。
  final num amount;

  /// 沒填就按了存。
  final bool tried;

  @override
  State<RateField> createState() => _RateFieldState();
}

class _RateFieldState extends State<RateField> {
  RateController get _rate => widget.controller;

  @override
  void initState() {
    super.initState();
    _rate._show(widget.currency);
    if (_rate._text.text.isEmpty) unawaited(_find());
  }

  Future<void> _find() async {
    final api = ApiClient.instance, code = widget.currency;
    for (final read in [
      api.exchangeRateBook,
      () => api.refreshExchangeRates([code]),
    ]) {
      String? found;
      try {
        final reply = await api.inLedger(widget.ledgerId, read);
        for (final one in (reply['rates'] as List).cast<Map>()) {
          if (one['currency'] == code) found = '${one['rateToTwd']}';
        }
      } catch (_) {
        // 讀不到就換下一個方法，最後請人自己填。
      }
      // 等的時候已經自己填了，或換了別的幣別。
      if (!mounted || _rate._currency != code || _rate._text.text.isNotEmpty) {
        return;
      }
      if (found == null) continue;
      _rate.type(code, found);
      return setState(() => _rate._show(code));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rate = _rate.valueOf(widget.currency);
    return ValueListenableBuilder(
      valueListenable: amountsHidden,
      builder: (context, hidden, _) => ApField(
        label: trKey('featuresTransactionsFxRateLabel', {
          'currency': widget.currency,
        }),
        controller: _rate._text,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.]'))],
        helper: rate == null
            ? null
            : trKey('uiAddAboutTwd', {
                'amount': hidden
                    ? hiddenAmount
                    : formatMoney(widget.amount * rate),
              }),
        error: widget.tried && rate == null
            ? trKey('uiReconcileAddNeedRate')
            : null,
        onChanged: (text) =>
            setState(() => _rate.type(widget.currency, text.trim())),
      ),
    );
  }
}
