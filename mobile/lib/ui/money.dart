import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../l10n.dart';
import 'icons.dart';
import 'money_format.dart';
import 'motion.dart';
import 'palette.dart';
import 'preferences.dart';

export 'money_format.dart';

/// 一筆錢是哪一種，決定顏色與正負號。
enum ApFlow {
  /// 一般文字色，前面加 `−`。
  expense,

  /// 藍色，前面加 `+`。
  income,

  /// 次文字色，不加正負號。
  transfer,
}

/// 畫面上的金額一律用這個元件，隱藏金額時會自動變成 `•••••`。
///
/// 字級由 [style] 給，沒給時跟著外層文字。數字一律等寬，不會用「…」截斷；
/// 位置窄的地方加 `fit: true`，會先縮小，再改寫成「185.9 萬」。
class ApMoney extends StatelessWidget {
  const ApMoney(
    this.value, {
    super.key,
    this.currency = 'TWD',
    this.sign = ApSign.auto,
    this.symbol = false,
    this.style,
    this.color,
    this.fit = false,
  }) : flow = null,
       cents = false,
       hero = false,
       live = false;

  /// 收入、支出、轉帳。[value] 給正數就好，正負號與顏色由 [flow] 決定。
  const ApMoney.flow(
    this.value,
    ApFlow this.flow, {
    super.key,
    this.currency = 'TWD',
    this.symbol = false,
    this.style = ApType.amountRow,
    this.color,
    this.fit = false,
    this.cents = false,
  }) : sign = ApSign.auto,
       hero = false,
       live = false;

  /// 整頁最大的數字：幣別是數字的一半大、顏色淡一階。會自動縮到放得下。
  const ApMoney.hero(
    this.value, {
    super.key,
    this.currency = 'TWD',
    this.sign = ApSign.auto,
    this.style = ApType.heroMobile,
    this.color,
    this.live = false,
  }) : flow = null,
       symbol = true,
       fit = true,
       cents = false,
       hero = true;

  final num value;
  final String currency;
  final ApSign sign;
  final bool symbol;
  final TextStyle? style;
  final Color? color;
  final bool fit;
  final ApFlow? flow;
  final bool hero;

  /// 台幣有小數也寫出來，給對帳用。平常只寫整數。
  final bool cents;

  /// 值變了底色亮一下，見 [ApLive]。只給會跟著記帳變動的總數，換月份要換 key。
  final bool live;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: amountsHidden,
    builder: (context, hidden, _) {
      final palette = context.ap;
      final base = DefaultTextStyle.of(context).style
          .merge(style)
          .copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
            letterSpacing: hero ? -.015 * (style?.fontSize ?? 52) : 0,
            color:
                color ??
                switch (flow) {
                  ApFlow.income => palette.income,
                  ApFlow.transfer => palette.text2,
                  ApFlow.expense => palette.text,
                  null => null,
                },
          );
      if (hidden) {
        return Text(
          hiddenAmount,
          semanticsLabel: trKey('uiAppAmountHidden'),
          style: base,
          maxLines: 1,
          softWrap: false,
        );
      }
      final (amount, mode) = switch (flow) {
        ApFlow.expense => (-value.abs(), ApSign.auto),
        ApFlow.income => (value.abs(), ApSign.always),
        ApFlow.transfer => (value.abs(), ApSign.never),
        null => (value, sign),
      };
      final full = formatMoney(
        amount,
        currency: currency,
        sign: mode,
        symbol: symbol,
        cents: cents,
      );
      if (!fit) {
        return Text.rich(_span(full, base), maxLines: 1, softWrap: false);
      }
      return LayoutBuilder(
        builder: (context, box) {
          final foreign = currency.trim().toUpperCase() != 'TWD';
          final short = formatShort(
            amount,
            sign: mode,
            mark: symbol || foreign ? currencyMark(currency) : '',
          );
          final size = base.fontSize ?? 16;
          TextStyle at(double scale) => base.copyWith(
            fontSize: size * scale,
            letterSpacing: (base.letterSpacing ?? 0) * scale,
          );
          for (final (text, scale) in [
            (full, 1.0),
            (full, .85),
            (full, .7),
            (short, .85),
          ]) {
            final span = _span(text, at(scale));
            if (_width(context, span) <= box.maxWidth) {
              final line = Text.rich(
                span,
                maxLines: 1,
                softWrap: false,
                semanticsLabel: full,
              );
              if (!live) return line;
              return Align(
                // 底色只到數字的寬度，不要鋪滿整列。
                alignment: AlignmentDirectional.centerStart,
                heightFactor: 1,
                child: ApLive(value: amount, child: line),
              );
            }
          }
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text.rich(
              _span(short, at(.7)),
              maxLines: 1,
              softWrap: false,
              semanticsLabel: full,
            ),
          );
        },
      );
    },
  );

  double _width(BuildContext context, InlineSpan span) {
    final painter = TextPainter(
      text: span,
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  TextSpan _span(String text, TextStyle base) {
    final mark = currencyMark(currency);
    final at = hero ? text.indexOf(mark) : -1;
    if (at < 0) return TextSpan(text: text, style: base);
    final size = base.fontSize ?? 16;
    return TextSpan(
      style: base,
      children: [
        if (at > 0) TextSpan(text: text.substring(0, at)),
        TextSpan(
          text: mark.trim(),
          style: TextStyle(
            fontSize: size * .5,
            fontWeight: FontWeight.w500,
            // 幣別和數字之間留一點空隙。
            letterSpacing: 0,
            color: base.color?.withValues(alpha: .78),
          ),
        ),
        TextSpan(
          text: ' ',
          style: TextStyle(fontSize: size * .5),
        ),
        TextSpan(text: text.substring(at + mark.length)),
      ],
    );
  }
}

/// 股票的漲跌：`+4,432 ▲0.38%`。金額寫正負號，三角形只放在百分比前面，不只靠
/// 顏色分辨。和網頁的寫法相同。
///
/// 至少要給 [amount] 或 [percent] 其中一個。隱藏金額時只藏金額，百分比照常顯示。
class ApChange extends StatelessWidget {
  const ApChange({
    super.key,
    this.amount,
    this.percent,
    this.currency = 'TWD',
    this.style = ApType.sub,
    this.tag = false,
  }) : assert(amount != null || percent != null);

  final num? amount;
  final num? percent;
  final String currency;
  final TextStyle style;

  /// 加上淡底色，單獨放在大數字旁邊時用。
  final bool tag;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: amountsHidden,
    builder: (context, hidden, _) {
      final palette = context.ap;
      // 四捨五入後是零就當作持平，不會出現「▲ 0」。
      final direction = _direction();
      final color = switch (direction) {
        > 0 => palette.up,
        < 0 => palette.down,
        _ => palette.text2,
      };
      String money(ApSign sign) =>
          formatMoney(amount!, currency: currency, sign: sign);
      final spoken = [
        if (amount != null)
          hidden ? trKey('uiAppAmountHidden') : money(ApSign.never),
        if (percent != null) formatPercent(percent!),
      ].join('，');
      final text = DefaultTextStyle.of(context).style
          .merge(style)
          .copyWith(
            color: color,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          );
      // 文字裡的元件會自己跟著字級放大，這裡不能再乘一次。
      final size = text.fontSize ?? 13;
      final body = Text.rich(
        TextSpan(
          children: [
            if (amount != null)
              TextSpan(text: hidden ? hiddenAmount : money(ApSign.always)),
            if (amount != null && percent != null)
              const TextSpan(text: '\u2002'),
            if (direction != 0 && percent != null)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(end: size * .2),
                  child: CustomPaint(
                    size: Size(size * .62, size * .56),
                    painter: _TrianglePainter(color, up: direction > 0),
                  ),
                ),
              ),
            if (percent != null) TextSpan(text: formatPercent(percent!)),
          ],
        ),
        style: text,
        semanticsLabel: switch (direction) {
          > 0 => trKey('uiAppUp', {'amount': spoken}),
          < 0 => trKey('uiAppDown', {'amount': spoken}),
          _ => spoken,
        },
      );
      if (!tag) return body;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: switch (direction) {
            > 0 => palette.upSoft,
            < 0 => palette.downSoft,
            _ => palette.surface2,
          },
          borderRadius: BorderRadius.circular(ApCorner.tag),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: body,
        ),
      );
    },
  );

  int _direction() {
    for (final (value, text) in [
      if (amount != null)
        (amount!, formatMoney(amount!, currency: currency, sign: ApSign.never)),
      if (percent != null) (percent!, formatPercent(percent!)),
    ]) {
      if (text.contains(RegExp('[1-9]'))) return value > 0 ? 1 : -1;
    }
    return 0;
  }
}

class _TrianglePainter extends CustomPainter {
  const _TrianglePainter(this.color, {required this.up});

  final Color color;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final path = up
        ? (Path()
            ..moveTo(size.width / 2, 0)
            ..lineTo(size.width, size.height)
            ..lineTo(0, size.height))
        : (Path()
            ..lineTo(size.width, 0)
            ..lineTo(size.width / 2, size.height));
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TrianglePainter old) =>
      old.color != color || old.up != up;
}

/// 頂欄的眼睛：切換全 App 的隱藏金額，並記住這台裝置的選擇。
class ApHideAmountsButton extends StatelessWidget {
  const ApHideAmountsButton({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: amountsHidden,
    builder: (context, hidden, _) => IconButton(
      tooltip: trKey(hidden ? 'uiAppShowAmounts' : 'uiAppHideAmounts'),
      onPressed: () => setAmountsHidden(!hidden),
      icon: Icon(
        hidden ? ApIcons.eyeOff : ApIcons.eye,
        size: 22,
        color: color ?? context.ap.text,
      ),
    ),
  );
}
