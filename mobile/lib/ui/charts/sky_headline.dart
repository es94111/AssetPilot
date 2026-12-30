// 天空上的大數字：標題、`NT$`、金額。
import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import '../money_format.dart';
import '../motion.dart';
import 'chart_theme.dart';
import 'sky_hero.dart';

/// 首頁最上面的大數字，例如「12 月還能花 NT$ 7,264」。
///
/// 放不下時先縮到較小的字級，再改用「萬」「億」，不會截斷。
class ApSkyHeadline extends StatelessWidget {
  const ApSkyHeadline({
    super.key,
    required this.label,
    required this.value,
    this.hidden = false,
  });

  final String label;

  /// 還沒讀到時是 null，保留一樣的高度。
  final num? value;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final sky = ApSkyScope.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= ApLayout.tablet;
        final first = wide ? ApType.hero : ApType.heroMobile;
        TextSpan span(String digits, TextStyle type) {
          final minus = digits.startsWith('\u2212');
          final style = chartText(
            context,
            type,
            sky.text,
          ).copyWith(letterSpacing: -0.015 * type.fontSize!);
          return TextSpan(
            style: style,
            children: [
              if (minus) ...[
                const TextSpan(text: '\u2212'),
                WidgetSpan(child: SizedBox(width: type.fontSize! * 0.06)),
              ],
              TextSpan(
                text: r'NT$',
                style: style.copyWith(
                  fontSize: type.fontSize! * 0.5,
                  height: type.height! * 2,
                  fontWeight: FontWeight.w500,
                  color: sky.text.withValues(alpha: 0.78),
                ),
              ),
              WidgetSpan(child: SizedBox(width: type.fontSize! * 0.09)),
              TextSpan(text: minus ? digits.substring(1) : digits),
            ],
          );
        }

        double width(TextSpan s, double gap) {
          final painter = TextPainter(
            text: TextSpan(
              children: [
                for (final c in s.children!)
                  if (c is TextSpan)
                    TextSpan(text: c.text, style: c.style ?? s.style),
              ],
            ),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout();
          return painter.width + gap;
        }

        final v = value;
        final full = hidden
            ? hiddenAmount
            : v == null
            ? ''
            : formatMoney(v);
        final options = [
          for (final digits in [full, if (!hidden && v != null) formatShort(v)])
            for (final type in [first, ApType.amountLarge, ApType.amountMid])
              (span(digits, type), type),
        ];
        final fit = options.firstWhere(
          (o) => width(o.$1, o.$2.fontSize! * 0.2) <= box.maxWidth,
          orElse: () => options.last,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: chartText(context, ApType.row, sky.text, FontWeight.w600),
            ),
            ConstrainedBox(
              // 還沒讀到時先留好高度
              constraints: BoxConstraints(
                minHeight: v == null && !hidden
                    ? scaler.scale(first.fontSize! * first.height!)
                    : 0,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                heightFactor: 1,
                child: v == null && !hidden
                    ? null
                    : hidden
                    ? Text.rich(fit.$1, maxLines: 1)
                    : ApLive(
                        // 月份或意思不同（還能花、會超出）就不是同一個數字。
                        key: ValueKey(label),
                        value: v!,
                        color: apSkyPalette(sky).fresh,
                        child: Text.rich(
                          fit.$1,
                          maxLines: 1,
                          semanticsLabel: formatMoney(v, symbol: true),
                        ),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}
