import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 發票上的金額，可能有小數。沒有提供時寫「—」，也跟著隱藏金額。
class TxPrice extends StatelessWidget {
  const TxPrice(this.value, {super.key, required this.style});

  final num? value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    if (value == null) return Text('—', style: style);
    if (value % 1 == 0) return ApMoney(value, style: style);
    return ValueListenableBuilder<bool>(
      valueListenable: amountsHidden,
      builder: (context, hidden, _) => Text(
        hidden ? hiddenAmount : formatPrice(value),
        semanticsLabel: hidden ? trKey('uiAppAmountHidden') : null,
        style: style,
      ),
    );
  }
}

/// 收據的紙：抬頭與內容之間有撕線，兩邊各一個缺口。
class TxPaper extends StatelessWidget {
  const TxPaper({super.key, required this.header, required this.body});

  final Widget header;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ApCorner.card),
        boxShadow: dark ? null : ApShadow.card,
      ),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ApCorner.card),
          side: dark ? BorderSide(color: p.line) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: header,
            ),
            CustomPaint(
              size: const Size(double.infinity, 16),
              painter: _TearPainter(
                hole: p.bg,
                dot: p.lineStrong,
                edge: dark ? p.line : null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: body,
            ),
          ],
        ),
      ),
    );
  }
}

class _TearPainter extends CustomPainter {
  const _TearPainter({required this.hole, required this.dot, this.edge});

  final Color hole;
  final Color dot;
  final Color? edge;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final paint = Paint()..color = hole;
    for (final x in [0.0, size.width]) {
      canvas.drawCircle(Offset(x, y), 7, paint);
      if (edge case final edge?) {
        canvas.drawCircle(
          Offset(x, y),
          7,
          Paint()
            ..color = edge
            ..style = PaintingStyle.stroke,
        );
      }
    }
    final dots = Paint()..color = dot;
    for (var x = 18.0; x <= size.width - 18; x += 7) {
      canvas.drawCircle(Offset(x, y), 1.1, dots);
    }
  }

  @override
  bool shouldRepaint(_TearPainter old) =>
      old.hole != hole || old.dot != dot || old.edge != edge;
}
