import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/add_types.dart';
import '../add/amount_expression.dart';
import '../add/amount_input.dart';
import '../add/amount_keypad.dart';
import '../ledger_title.dart' show OtherLedgerNote;
import 'plan_form.dart';
import 'plan_widgets.dart';

/// 用記一筆的數字鍵盤輸入金額，可以打算式。
class PlanAmount extends ChangeNotifier with AmountInput {
  PlanAmount({this.currency = 'TWD', num? value}) {
    if (value != null && value > 0) {
      setAmount(plainNumber(value, decimals: decimals));
    }
  }

  final String currency;

  @override
  int get decimals => currencyDecimals(currency);

  /// 沒有輸入時是 null。
  num? get value => amount.isEmpty || !result.ok ? null : result.value;

  /// 可以是 0 的金額。沒有輸入或算式不對時是 null。
  num? get valueOrZero =>
      result.status == AmountStatus.notPositive && !amount.hasOperator
      ? 0
      : value;

  void need() {
    problem = AddProblem.amount;
    changed();
  }

  String? get message => switch (result.status) {
    _ when problem != AddProblem.amount => null,
    AmountStatus.divideByZero => trKey('uiAddDivideByZero'),
    AmountStatus.tooBig => trKey('uiAddTooBig'),
    AmountStatus.notPositive => trKey('uiAddNotPositive'),
    _ => trKey('uiAddNeedAmount'),
  };
}

/// 沒有千分位的數字：`1200`、`12.50`。
String plainNumber(num value, {int decimals = 2}) =>
    value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(decimals);

/// 可以直接帶入的金額，例如「上個月花的」。
typedef AmountHint = ({String label, num value});

/// 別的裝置剛改過這個金額。[theirs] 是現在的，null 是已經刪掉。
class AmountConflict implements Exception {
  const AmountConflict(this.theirs);

  final num? theirs;
}

/// 打開鍵盤輸入一個金額，取消時是 null。
///
/// [onSave] 有給時，按下按鈕先存，回傳錯誤說明就留在面板上；null 才關閉。
/// 丟出 [AmountConflict] 會並排兩邊的金額，讓使用者選。[zero] 是可以填 0。
Future<num?> pickAmount(
  BuildContext context, {
  required String title,
  num? value,
  String currency = 'TWD',
  num? max,
  String? saveLabel,
  String? note,
  bool zero = false,
  List<AmountHint> hints = const [],
  Future<String?> Function(num value)? onSave,
}) => apOpenSheet<num>(
  context,
  // 存到一半時不能往下拉掉，不然看不到有沒有存好。
  drag: onSave == null,
  dismissible: onSave == null,
  (_) => _AmountSheet(
    title: title,
    value: value,
    currency: currency,
    max: max,
    saveLabel: saveLabel ?? trKey('uiAppDone'),
    note: note,
    zero: zero,
    hints: hints,
    onSave: onSave,
  ),
);

class _AmountSheet extends StatefulWidget {
  const _AmountSheet({
    required this.title,
    required this.value,
    required this.currency,
    required this.max,
    required this.saveLabel,
    required this.note,
    required this.zero,
    required this.hints,
    required this.onSave,
  });

  final String title, currency, saveLabel;
  final num? value, max;
  final String? note;
  final bool zero;
  final List<AmountHint> hints;
  final Future<String?> Function(num value)? onSave;

  @override
  State<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<_AmountSheet> {
  final _ledgerId = ApiClient.instance.activeLedgerId;
  late final _amount = PlanAmount(
    currency: widget.currency,
    value: widget.value,
  );
  bool _busy = false;
  String? _error;
  AmountConflict? _conflict;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = widget.zero ? _amount.valueOrZero : _amount.value;
    if (value == null || value <= 0 && !widget.zero) return _amount.need();
    if (widget.max case final max? when value > max) {
      setState(
        () => _error = trKey('uiAppPlanMax', {'amount': formatMoney(max)}),
      );
      return;
    }
    final save = widget.onSave;
    if (save == null) return Navigator.pop(context, value);
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    AmountConflict? conflict;
    try {
      error = await save(value);
    } on AmountConflict catch (found) {
      conflict = found;
      error = trKey('uiAppPlanConflictForm');
    }
    if (!mounted) return;
    if (error == null) return apClose(context, value);
    setState(() {
      _busy = false;
      _error = error;
      _conflict = conflict;
    });
  }

  void _useTheirs() {
    final theirs = _conflict?.theirs;
    if (theirs == null) return Navigator.pop(context);
    _amount.setAmount(plainNumber(theirs));
    setState(() {
      _conflict = null;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final chips = [
      for (final hint in widget.hints)
        ApChip(
          label: '${hint.label} ${formatMoney(hint.value)}',
          selected: _amount.value == hint.value,
          onTap: () => _amount.setAmount(plainNumber(hint.value)),
        ),
    ];
    return PopScope(
      canPop: !_busy,
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, event) =>
            _busy ? KeyEventResult.handled : handleAmountKey(_amount, event),
        child: ListenableBuilder(
          listenable: _amount,
          builder: (context, _) => ApSheet(
            title: widget.title,
            scrollable: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 放不下時只捲上面，鍵盤和「存好」一直看得到。
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_conflict case AmountConflict(:final theirs)) ...[
                          PlanConflict(
                            differences: [
                              (
                                label: widget.title,
                                theirs: theirs == null
                                    ? trKey('uiAppPlanGoneShort')
                                    : planMoney(theirs),
                                mine: planMoney(_amount.value ?? 0),
                              ),
                            ],
                            onTheirs: _useTheirs,
                          ),
                          const SizedBox(height: 8),
                        ],
                        // 沒有 onSave 時只是把數字交給打開它的那一頁。
                        if (widget.onSave != null) OtherLedgerNote(_ledgerId),
                        AmountDisplay(amount: _amount),
                        if (widget.note != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            widget.note!,
                            textAlign: TextAlign.end,
                            style: ApType.sub.copyWith(color: context.ap.text2),
                          ),
                        ],
                        if (widget.hints.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          AbsorbPointer(
                            absorbing: _busy,
                            // 字很大時排成一列往旁邊滑，不把鍵盤擠到畫面外。
                            child:
                                MediaQuery.textScalerOf(context).scale(16) < 22
                                ? Wrap(
                                    alignment: WrapAlignment.end,
                                    spacing: 8,
                                    children: chips,
                                  )
                                : SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(spacing: 8, children: chips),
                                  ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        if (_error != null) _SheetError(_error!),
                      ],
                    ),
                  ),
                ),
                AmountKeypad(
                  form: _amount,
                  keyHeight: height < 720 ? 44 : 52,
                  saveLabel: _conflict == null
                      ? widget.saveLabel
                      : trKey('uiAppPlanSaveMine'),
                  busy: _busy,
                  onSave: _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetError extends StatelessWidget {
  const _SheetError(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: ApType.body.copyWith(color: context.ap.danger),
        textAlign: TextAlign.end,
      ),
    ),
  );
}

/// 正在輸入的金額：上面小字是算式或「1.2 萬」，下面是大數字。和記一筆同樣的外觀。
class AmountDisplay extends StatelessWidget {
  const AmountDisplay({super.key, required this.amount});

  final PlanAmount amount;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final number = amount.amount.display(amount.decimals);
    final wrong = amount.message;
    final result = amount.result;
    final note =
        wrong ??
        (amount.amount.hasOperator
            ? '${amount.amount.formula}${result.rounded ? ' ≈' : ''}'
            : result.ok && result.value >= 10000
            ? formatShort(result.value)
            : '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          note,
          textAlign: TextAlign.end,
          style: ApType.body.copyWith(
            color: wrong == null ? p.text2 : p.danger,
            fontWeight: wrong == null ? null : FontWeight.w600,
          ),
        ),
        Semantics(
          liveRegion: true,
          label: trKey('uiAddAmountIs', {
            'amount': number,
            'currency': amount.currency,
          }),
          child: ExcludeSemantics(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: SizedBox(
                height: 60,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        currencyMark(amount.currency).trim(),
                        style: ApType.title.copyWith(
                          color: p.text2,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 6),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: amount.amountSelected
                              ? p.accent.withValues(alpha: .16)
                              : null,
                          borderRadius: BorderRadius.circular(ApCorner.tag),
                        ),
                        child: Text(
                          number,
                          key: const ValueKey('plan-amount'),
                          maxLines: 1,
                          style: ApType.heroMobile.copyWith(
                            letterSpacing: -.8,
                            color: amount.amount.isEmpty ? p.text3 : p.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
