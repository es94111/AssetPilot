import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../l10n.dart';
import 'palette.dart';

/// 接下來要付的錢，一筆一張票：左邊日期、右邊名稱與金額。
///
/// 票和票之間是撕線，兩側有缺口。[header] 通常是 `ApCardHeader`，和第一張票相連。
class ApTicketStack extends StatelessWidget {
  const ApTicketStack({
    super.key,
    this.header,
    required this.tickets,
    this.footer,
  });

  final Widget? header;
  final List<ApTicket> tickets;

  /// 最後一張票下面的一句話，例如「還有 4 筆」，中間也是撕線。
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _TicketBody(
      color: p.surface,
      dots: p.lineStrong,
      border: dark ? p.line : null,
      shadows: dark ? const [] : ApShadow.card,
      children: [
        for (final (index, ticket) in tickets.indexed)
          index == 0 && header != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [header!, ticket],
                )
              : ticket,
        ?footer,
      ],
    );
  }
}

/// [ApTicketStack] 裡的一張票。
class ApTicket extends StatelessWidget {
  const ApTicket({
    super.key,
    required this.date,
    required this.title,
    this.subtitle,
    required this.amount,
    this.onTap,
  });

  final DateTime date;
  final String title;
  final String? subtitle;

  /// 用 `ApMoney.flow`。
  final Widget amount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final stacked = scale >= 1.4;
    final weekday = trKey('uiAppWeekdays').split(',')[date.weekday - 1];
    final money = DefaultTextStyle.merge(
      style: ApType.amountRow,
      textAlign: TextAlign.end,
      child: amount,
    );
    final name = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: ApType.row),
        if (subtitle != null)
          Text(subtitle!, style: ApType.sub.copyWith(color: p.text3)),
        if (stacked) money,
      ],
    );
    return MergeSemantics(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: ApLayout.rowPhone),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 60 * scale.clamp(1, 2.2),
                  child: Semantics(
                    label: '${date.month}/${date.day} $weekday',
                    excludeSemantics: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${date.month}/${date.day}',
                          maxLines: 1,
                          softWrap: false,
                          style: ApType.section.copyWith(
                            fontSize: 20,
                            height: 24 / 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          weekday,
                          style: ApType.tiny.copyWith(color: p.text2),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: name),
                if (!stacked) ...[const SizedBox(width: 12), money],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 票的形狀要等每張票量完高度才知道缺口在哪裡，所以自己畫。
class _TicketBody extends MultiChildRenderObjectWidget {
  const _TicketBody({
    required this.color,
    required this.dots,
    required this.border,
    required this.shadows,
    required super.children,
  });

  final Color color;
  final Color dots;
  final Color? border;
  final List<BoxShadow> shadows;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTickets(this, Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, _RenderTickets renderObject) =>
      renderObject
        ..config = this
        ..textDirection = Directionality.of(context);
}

class _RenderTickets extends RenderFlex {
  _RenderTickets(this._config, TextDirection direction)
    : super(
        direction: Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        textDirection: direction,
      );

  static const _notch = 7.0;

  _TicketBody _config;
  set config(_TicketBody value) {
    _config = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final bounds = offset & size;
    final cuts = <double>[];
    var child = firstChild;
    while (child != null) {
      final parent = child.parentData! as FlexParentData;
      if (child != firstChild) cuts.add(offset.dy + parent.offset.dy);
      child = parent.nextSibling;
    }
    var shape = Path()
      ..addRRect(
        RRect.fromRectAndRadius(bounds, const Radius.circular(ApCorner.card)),
      );
    if (cuts.isNotEmpty) {
      final holes = Path();
      for (final y in cuts) {
        for (final x in [bounds.left, bounds.right]) {
          holes.addOval(Rect.fromCircle(center: Offset(x, y), radius: _notch));
        }
      }
      shape = Path.combine(PathOperation.difference, shape, holes);
    }
    for (final shadow in _config.shadows) {
      canvas.drawPath(shape.shift(shadow.offset), shadow.toPaint());
    }
    canvas.drawPath(shape, Paint()..color = _config.color);
    if (_config.border case final border?) {
      canvas.drawPath(
        shape,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke,
      );
    }
    final dot = Paint()..color = _config.dots;
    for (final y in cuts) {
      for (var x = bounds.left + 18; x <= bounds.right - 18; x += 7) {
        canvas.drawCircle(Offset(x, y), 1, dot);
      }
    }
    context.pushClipPath(
      needsCompositing,
      offset,
      Offset.zero & size,
      shape.shift(-offset),
      super.paint,
    );
  }
}
