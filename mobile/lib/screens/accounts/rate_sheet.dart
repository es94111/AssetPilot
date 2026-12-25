import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'account_fields.dart';

/// 匯率最多寫六位小數，後面的 0 不寫。
String rateText(num rate) => rate == rate.roundToDouble()
    ? '${rate.round()}'
    : rate
          .toStringAsFixed(6)
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceFirst(RegExp(r'\.$'), '');

/// 新增或修改一種幣別的匯率。取消時回傳 null；要刪除時匯率是 null。
Future<(String, num?)?> showRateSheet(
  BuildContext context, {
  required String? currency,
  required num? rate,
  required Set<String> taken,
}) => apShowSheet<(String, num?)>(
  context,
  title: currency == null ? trKey('uiAppAccRateAdd') : currencyName(currency),
  builder: (_) => _RateSheet(currency: currency, rate: rate, taken: taken),
);

class _RateSheet extends StatefulWidget {
  const _RateSheet({
    required this.currency,
    required this.rate,
    required this.taken,
  });

  final String? currency;
  final num? rate;
  final Set<String> taken;

  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  late final _code = TextEditingController(text: widget.currency);
  late final _rate = TextEditingController(
    text: widget.rate == null ? '' : rateText(widget.rate!),
  );
  bool _checked = false;

  @override
  void dispose() {
    _code.dispose();
    _rate.dispose();
    super.dispose();
  }

  String get _currency => _code.text.trim().toUpperCase();
  num? get _value => num.tryParse(_rate.text.trim().replaceAll(',', ''));

  String? get _codeProblem => _currency == 'TWD'
      ? 'uiAppAccRateTwd'
      : !RegExp(r'^[A-Z]{3}$').hasMatch(_currency)
      ? 'uiAppAccRateBadCode'
      : widget.currency == null && widget.taken.contains(_currency)
      ? 'uiAppAccRateTaken'
      : null;

  String? get _rateProblem {
    final value = _value;
    return value == null || !(value > 0 && value < 1000000)
        ? 'uiAppAccRateBad'
        : null;
  }

  void _save() {
    setState(() => _checked = true);
    if (_codeProblem != null || _rateProblem != null) return;
    Navigator.pop(context, (_currency, _value));
  }

  @override
  Widget build(BuildContext context) {
    String? error(String? key) => _checked && key != null ? trKey(key) : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.currency == null) ...[
            ApField(
              label: trKey('uiAppAccCurrency'),
              hint: trKey('uiAppAccRateCodeHint'),
              controller: _code,
              error: error(_codeProblem),
              autofocus: true,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
          ],
          ApField(
            label: trKey('uiAppAccRateOne', {
              'currency': _currency.isEmpty
                  ? trKey('uiAppAccForeign')
                  : _currency,
            }),
            hint: '31.5',
            controller: _rate,
            error: error(_rateProblem),
            autofocus: widget.currency != null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 20),
          ApButton(label: trKey('uiAddSave'), large: true, onPressed: _save),
          if (widget.rate != null) ...[
            const SizedBox(height: 8),
            ApButton.danger(
              label: trKey('commonDelete'),
              large: true,
              onPressed: () => Navigator.pop(context, (_currency, null)),
            ),
          ],
        ],
      ),
    );
  }
}
