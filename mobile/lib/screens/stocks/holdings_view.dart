import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'invest_models.dart';

/// 持股一列右邊寫什麼：市值和帳面損益，或現價和今天漲跌。
enum HoldingFigure { profit, day }

enum HoldingSort { value, day, profit, rate, symbol }

/// 持股清單的看法，記在這台裝置上。
class HoldingsView {
  const HoldingsView({
    this.figure = HoldingFigure.profit,
    this.sort = HoldingSort.value,
    this.reverse = false,
  });

  static const _key = 'assetpilot.invest.holdings.v1';

  final HoldingFigure figure;
  final HoldingSort sort;

  /// 由小到大。
  final bool reverse;

  static Future<HoldingsView> load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      if (saved == null) return const HoldingsView();
      final json = jsonDecode(saved) as Json;
      return HoldingsView(
        figure: HoldingFigure.values.byName('${json['figure']}'),
        sort: HoldingSort.values.byName('${json['sort']}'),
        reverse: json['reverse'] == true,
      );
    } catch (_) {
      return const HoldingsView();
    }
  }

  Future<void> save() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _key,
      jsonEncode({'figure': figure.name, 'sort': sort.name, 'reverse': reverse}),
    );
  }

  /// 由大到小（或反過來），不知道的一定排最後；一樣時照代號。
  List<Holding> order(Iterable<Holding> stocks) {
    num? key(Holding s) => switch (sort) {
      HoldingSort.value => s.valueTwd,
      HoldingSort.profit => s.profitTwd,
      HoldingSort.rate => s.returnRate,
      HoldingSort.day => s.dayPercent,
      HoldingSort.symbol => null,
    };
    return [...stocks]..sort((a, b) {
      final (x, y) = (key(a), key(b));
      if (x != null && y != null && x != y) {
        return reverse ? x.compareTo(y) : y.compareTo(x);
      }
      if ((x == null) != (y == null)) return x == null ? 1 : -1;
      final order = a.symbol.compareTo(b.symbol);
      return sort == HoldingSort.symbol && reverse ? -order : order;
    });
  }
}
