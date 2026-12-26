import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../offline/connectivity_service.dart';
import '../../ui/ui.dart';
import 'exact.dart';
import 'invest_models.dart' show daysBetween;

/// 投資區的文字，鍵都在 `ui.app.stock.` 底下。
String investText(String name, [Map<String, Object?>? vars]) {
  final key = 'uiAppStock$name';
  return trKey(key, vars);
}

const missingText = '—';

/// `2,700`、`12.3456`。隱藏金額時也藏起來，因為股價是公開的，乘一下就知道市值。
String sharesText(num shares) =>
    amountsHidden.value ? hiddenAmount : plainShares(shares);

String plainShares(num shares) {
  final text = Exact.of(shares).toString();
  final point = text.indexOf('.');
  final whole = formatMoney(
    num.parse(point < 0 ? text : text.substring(0, point)),
  );
  return point < 0 ? whole : '$whole${text.substring(point)}';
}

/// 每股價格：`68.40`、`US$628.90`。
String priceText(num? price, String currency) {
  if (price == null) return missingText;
  final digits = formatPrice(price);
  return currency == 'TWD' ? digits : '${currencyMark(currency)}$digits';
}

/// 自己買賣的每股價格。和股價不同，不是公開的，所以隱藏金額時也藏起來。
String dealPriceText(num price, String currency) =>
    amountsHidden.value ? hiddenAmount : priceText(price, currency);

/// `今天`、`昨天`，其他寫 `12/19 週五`，不是今年再加年份。
String dayText(DateTime date, DateTime today) {
  if (DateUtils.isSameDay(date, today)) return trKey('featuresCalendarToday');
  final text = ApDateHeader.text(date, today);
  final space = text.indexOf('\u3000');
  return space < 0 ? text : text.substring(space + 1);
}

/// 股價是哪一天的：`今天`、一週內寫 `週五`，再早寫 `12/18`。和網頁相同。
String quoteDay(DateTime date, DateTime today) {
  return switch (daysBetween(date, today)) {
    0 => trKey('featuresCalendarToday'),
    > 0 && < 7 => investText('Weekday${date.weekday}'),
    _ => shortDay(date, today),
  };
}

/// `12/19`，不是今年再加年份。
String shortDay(DateTime date, DateTime today) =>
    '${date.year == today.year ? '' : '${date.year}/'}${date.month}/${date.day}';

String ymd(DateTime date) => LedgerDate.ymd(date);

/// 賺是 [ApPalette.up]、賠是 [ApPalette.down]，持平用次要文字色。
Color trendColor(BuildContext context, num value) => switch (value) {
  > 0 => context.ap.up,
  < 0 => context.ap.down,
  _ => context.ap.text2,
};

/// 沒有資料。朗讀時說清楚，不是念一條線。
class MissingValue extends StatelessWidget {
  const MissingValue({super.key, this.style});

  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    missingText,
    semanticsLabel: investText('NoData'),
    style: (style ?? const TextStyle()).copyWith(color: context.ap.text3),
  );
}

/// 賺賠的金額：`+27,649`、`−4,068`，有顏色也有正負號。不知道時是「—」。
class ProfitMoney extends StatelessWidget {
  const ProfitMoney(
    this.value, {
    super.key,
    this.currency = 'TWD',
    this.style,
    this.fit = false,
    this.plain = false,
  });

  final num? value;
  final String currency;
  final TextStyle? style;
  final bool fit;

  /// 不上色，放在算式裡用。
  final bool plain;

  @override
  Widget build(BuildContext context) => switch (value) {
    null => MissingValue(style: style),
    final value => ApMoney(
      value,
      currency: currency,
      sign: ApSign.always,
      style: style,
      color: plain ? null : trendColor(context, value),
      fit: fit,
    ),
  };
}

/// 清單右邊的賺賠 `+25,003 ▲7.56%`：金額和百分比各自對齊，像表格一樣好比較。
class ProfitColumns extends StatelessWidget {
  const ProfitColumns({
    super.key,
    required this.amount,
    this.percent,
    this.currency = 'TWD',
  });

  final num amount;
  final num? percent;
  final String currency;

  static final style = ApType.sub.copyWith(
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w500,
  );

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: ApChange(amount: amount, currency: currency, style: style),
        ),
        if (percent case final percent?)
          ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: MediaQuery.textScalerOf(context).scale(70),
            ),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              widthFactor: 1,
              heightFactor: 1,
              child: ApChange(percent: percent, style: style),
            ),
          ),
      ],
    );
  }
}

/// 小標籤：唯讀、美股、已下市。
class SmallTag extends StatelessWidget {
  const SmallTag(this.text, {super.key, this.warn = false});

  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: warn ? p.warnSoft : p.surface2,
        borderRadius: BorderRadius.circular(ApCorner.tag),
      ),
      child: Text(
        text,
        style: ApType.sub.copyWith(color: warn ? p.warn : p.text2),
      ),
    );
  }
}

/// 讀不到時說對原因，再給「再試一次」。
class InvestErrorState extends StatelessWidget {
  const InvestErrorState({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final (title, message) = switch (error) {
      ApiException(serverOld: true) => (
        trKey('uiAppOldServerTitle'),
        trKey('uiAppOldServerBody'),
      ),
      ApiException(statusCode: 403, :final message) => (
        trKey('asyncStateForbiddenTitle'),
        message,
      ),
      _ when !ConnectivityService.instance.online => (
        trKey('asyncStateOfflineTitle'),
        trKey('asyncStateOfflineHint'),
      ),
      _ => (trKey('asyncStateFailedTitle'), trKey('asyncStateFailedHint')),
    };
    return ApErrorState(title: title, message: message, onRetry: onRetry);
  }
}

/// 一行說明，左邊有圖示。給「不含沒有股價的」這類要留意的事。
class InvestNote extends StatelessWidget {
  const InvestNote(
    this.text, {
    super.key,
    this.icon = ApIcons.info,
    this.warn = false,
    this.action,
    this.onAction,
  });

  final String text;
  final IconData icon;
  final bool warn;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Semantics(
      container: true,
      child: Row(
        children: [
          Icon(icon, size: 16, color: warn ? p.warn : p.text3),
          const SizedBox(width: 6),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(text, style: ApType.sub.copyWith(color: p.text2)),
            ),
          ),
          if (action != null)
            ApButton.text(label: action!, onPressed: onAction),
        ],
      ),
    );
  }
}

/// 標題列右邊的小按鈕：圖示加目前的選擇。
class HeadingButton extends StatelessWidget {
  const HeadingButton({
    super.key,
    required this.icon,
    required this.label,
    required this.semantics,
    required this.onTap,
  });

  final IconData icon;
  final String label;

  /// 朗讀時說明這是什麼，例如「排序方式，市值」。
  final String semantics;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = context.ap.text2;
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(ApCorner.control),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: ApLayout.touch,
              minWidth: ApLayout.touch,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    style: ApType.body.copyWith(
                      fontSize: 14,
                      height: 20 / 14,
                      fontWeight: FontWeight.w500,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
