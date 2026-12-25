import '../../api_client.dart';
import '../home/home_data.dart';
import 'budget_source.dart';

/// 前三個月花了多少，用來建議預算。由近到遠，一筆紀錄都沒有的月份不放進來。
class BudgetHistory {
  const BudgetHistory(this.months, {this.lastRecorded = false});

  final List<HomeData> months;

  /// 上個月有紀錄，[months] 的第一個就是上個月。
  final bool lastRecorded;

  static const none = BudgetHistory([]);

  static Future<BudgetHistory> load(DateTime month) async {
    final api = ApiClient.instance;
    final raw = await Future.wait([
      for (var back = 1; back <= 3; back++)
        api.home(monthKey(DateTime(month.year, month.month - back))),
    ]);
    final all = [for (final json in raw) HomeData.fromJson(json)];
    return BudgetHistory([
      for (final item in all)
        if (!item.empty) item,
    ], lastRecorded: !all.first.empty);
  }

  /// 每個月花多少。整個月用空字串；子分類沒有這份資料，回傳空的。
  List<num> of(String categoryId, {bool child = false}) => child
      ? const []
      : [
          for (final month in months)
            categoryId.isEmpty
                ? month.expense
                : month.expenseCategories
                          .where((c) => c.id == categoryId)
                          .firstOrNull
                          ?.amount ??
                      0,
        ];

  /// 平均一個月收入，沒有紀錄時是 null。
  num? get income => months.isEmpty
      ? null
      : months.fold<num>(0, (sum, m) => sum + m.income) / months.length;
}
