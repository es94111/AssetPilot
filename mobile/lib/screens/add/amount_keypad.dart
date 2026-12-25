import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'amount_expression.dart';
import 'amount_input.dart';

/// 數字鍵盤與「存好」。7-8-9 在上，運算在右欄；長按退格全部清掉。
///
/// 按鍵大小不跟著字級放大，換成大字時分類仍看得到。
class AmountKeypad extends StatelessWidget {
  const AmountKeypad({
    super.key,
    required this.form,
    required this.keyHeight,
    required this.saveLabel,
    required this.onSave,
    required this.busy,
  });

  final AmountInput form;
  final double keyHeight;
  final String saveLabel;

  /// 沒辦法存的時候是 null。
  final VoidCallback? onSave;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    // 矮螢幕把空隙縮小，多留一點給分類。
    final gap = keyHeight < 50 ? 6.0 : 8.0;
    Widget digit(String text, {String? label}) => _Key(
      height: keyHeight,
      label: label ?? text,
      onTap: () => form.typeDigits(text),
      child: Text(text),
    );
    Widget operator(AmountOp op, IconData icon, String label) => _Key(
      height: keyHeight,
      label: trKey(label),
      soft: true,
      onTap: () => form.typeOperator(op),
      child: Icon(icon, size: 22),
    );
    final rows = [
      [
        digit('7'),
        digit('8'),
        digit('9'),
        operator(AmountOp.divide, ApIcons.divide, 'uiAddKeyDivide'),
      ],
      [
        digit('4'),
        digit('5'),
        digit('6'),
        operator(AmountOp.multiply, ApIcons.x, 'uiAddKeyMultiply'),
      ],
      [
        digit('1'),
        digit('2'),
        digit('3'),
        operator(AmountOp.subtract, ApIcons.minus, 'uiAddKeySubtract'),
      ],
      [
        // 沒有小數的幣別不給小數點，才不會把 120 記成 1.20。
        form.decimals == 0
            ? digit('00', label: trKey('uiAddKeyDoubleZero'))
            : _Key(
                height: keyHeight,
                label: trKey('uiAddKeyPoint'),
                onTap: form.typeDot,
                child: const Text('.'),
              ),
        digit('0'),
        _Key(
          height: keyHeight,
          label: trKey('uiAddKeyDelete'),
          soft: true,
          onTap: form.backspace,
          onLongPress: form.clearAmount,
          child: const Icon(ApIcons.delete, size: 24),
        ),
        operator(AmountOp.add, ApIcons.plus, 'uiAddKeyAdd'),
      ],
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.bg,
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, gap, 16, 0),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: AbsorbPointer(
            absorbing: busy,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final row in rows)
                  Padding(
                    padding: EdgeInsets.only(bottom: gap),
                    child: Row(
                      children: [
                        for (final (index, key) in row.indexed) ...[
                          if (index > 0) const SizedBox(width: 8),
                          Expanded(child: key),
                        ],
                      ],
                    ),
                  ),
                ApButton(
                  key: const ValueKey('add-save'),
                  label: saveLabel,
                  large: true,
                  busy: busy,
                  onPressed: onSave,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.height,
    required this.label,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.soft = false,
  });

  final double height;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  /// 運算與退格用次表面，和數字分得開。
  final bool soft;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final ink = soft ? p.text2 : p.text;
    final radius = BorderRadius.circular(ApCorner.control);
    return Semantics(
      button: true,
      label: label,
      // 裡面不朗讀，動作要寫在這一層，報讀軟體才按得動。
      onTap: onTap,
      onLongPress: onLongPress,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: soft
                ? null
                : [BoxShadow(color: p.line, offset: const Offset(0, 1))],
          ),
          child: Material(
            color: soft ? p.surface2 : p.surface,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              // 焦點留給實體鍵盤，螢幕上的鍵不需要一顆一顆切換。
              canRequestFocus: false,
              child: SizedBox(
                height: height,
                child: Center(
                  child: IconTheme.merge(
                    data: IconThemeData(color: ink),
                    child: DefaultTextStyle.merge(
                      style: ApType.title.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w500,
                      ),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 平板接實體鍵盤時，直接打數字與運算符號。有輸入框在打字時不攔截。
KeyEventResult handleAmountKey(AmountInput form, KeyEvent event) {
  if (event is KeyUpEvent) return KeyEventResult.ignored;
  final char = event.character;
  if (event.logicalKey == LogicalKeyboardKey.backspace) {
    form.backspace();
  } else if (char != null && RegExp(r'^\d$').hasMatch(char)) {
    form.typeDigits(char);
  } else if (char == '.') {
    form.typeDot();
  } else {
    final op = switch (char) {
      '+' => AmountOp.add,
      '-' => AmountOp.subtract,
      '*' => AmountOp.multiply,
      '/' => AmountOp.divide,
      _ => null,
    };
    if (op == null) return KeyEventResult.ignored;
    form.typeOperator(op);
  }
  return KeyEventResult.handled;
}
