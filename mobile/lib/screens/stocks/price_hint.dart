import '../../api_client.dart';
import 'invest_models.dart';
import 'invest_text.dart';

/// 建議的價格與它是哪一天的。舊的伺服器不會說是哪一天，日期是 null。
typedef PriceHint = ({num price, DateTime? date});

/// [day] 那天附近的股價：最近的用現價，以前的用那天的收盤價。沒有時是 null。
///
/// 只是建議，要使用者按了才帶入。美股沒有以前的股價可以查。
Future<PriceHint?> priceHintFor(
  Holding stock,
  DateTime day,
  DateTime today,
) async {
  final quoted = stock.quoteDate;
  final recent = quoted == null ? day == today : !day.isBefore(quoted);
  if (recent) {
    return stock.priced ? (price: stock.price!, date: quoted) : null;
  }
  if (stock.us) return null;
  final json = await ApiClient.instance.stockHistory(
    stock.id,
    // 往前多看幾天，那天休市時用前一個交易日。
    from: ymd(DateTime(day.year, day.month, day.day - 12)),
    to: ymd(day),
  );
  PriceHint? last;
  for (final candle in jsonRows(json['candles'], (row) => row)) {
    final date = DateTime.tryParse(jsonText(candle['date']));
    final close = jsonNumber(candle['close']);
    if (date == null || close == null || close <= 0 || date.isAfter(day)) {
      continue;
    }
    if (last == null || date.isAfter(last.date!)) {
      last = (price: close, date: date);
    }
  }
  return last;
}
