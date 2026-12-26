import 'dart:math';

import '../../api/recurring_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../offline/connectivity_service.dart';
import '../transactions/tx_refs.dart';
import 'plan_dates.dart';
import 'plan_form.dart';
import 'plan_models.dart';
import 'plan_save.dart';
import 'plan_widgets.dart';
import 'plan_words.dart';

Future<List<Recurring>> listRecurring() async => [
  for (final row in planRows(await ApiClient.instance.recurring()))
    Recurring.fromJson(row),
];

/// 帳上這一筆和要存的內容一樣。舊的伺服器把金額存成台幣整數，換回原幣會差一點點。
bool sameRecurring(Recurring item, Map<String, dynamic> body) {
  final rate = num.tryParse(item.fxRate) ?? 1;
  final slack = item.currency == 'TWD' || rate <= 0
      ? .5
      : item.originalAmount != null
      ? .006
      : .51 / rate + .006;
  return item.type == body['type'] &&
      item.currency == body['currency'] &&
      (originalAmount(item) - (body['amount'] as num)).abs() <= slack &&
      item.categoryId == body['categoryId'] &&
      item.accountId == body['accountId'] &&
      item.frequency == body['frequency'] &&
      item.startDate == body['startDate'] &&
      item.note == body['note'] &&
      // 留空的由伺服器決定，沒辦法比。
      _near(rate, body['fxRate'], .00005) &&
      _near(item.fxFee, body['fxFee'], .5) &&
      item.excludeFromStats == body['excludeFromStats'];
}

bool _near(num saved, Object? wanted, num slack) =>
    wanted is! num || (saved - wanted).abs() <= slack;

/// 暫停或恢復。伺服器只有「切換」，重送會變回去，所以送之前先看現在是哪一種，
/// 沒收到回應時再看一次，不重送。
Future<PlanSaved> setRecurringActive(String id, bool active) async {
  Future<Recurring?> now() async =>
      (await listRecurring()).where((item) => item.id == id).firstOrNull;
  final before = await now();
  if (before == null) return PlanSaved.gone;
  if (before.isActive == active) return PlanSaved.saved;
  try {
    await ApiClient.instance.toggleRecurring(id);
    return PlanSaved.saved;
  } catch (error) {
    if (error is ApiException && error.statusCode == 404) return PlanSaved.gone;
    if (!planUncertain(error)) rethrow;
  }
  try {
    if ((await now())?.isActive == active) return PlanSaved.saved;
  } catch (_) {
    // 還是連不上。
  }
  throw const PlanUnsure();
}

/// 補記了幾筆交易，還有幾筆固定收支補不了。
typedef CaughtUp = ({int posted, int left});

/// 把 [seen]（畫面上的固定收支）到今天為止沒記的都補上。沒收到可以用的回應時丟出
/// [PlanUnsure]：同一期不會記兩次，可以再按一次。
///
/// 伺服器收到任何請求都會先自動補記，那些不算在它回的筆數裡，補不了的也只寫進它的紀錄，
/// 所以要重讀清單，才知道實際多了幾筆、還剩哪些。
Future<CaughtUp> catchUpRecurring(List<Recurring> seen) async {
  final offline = !ConnectivityService.instance.online;
  final int said;
  try {
    said = await ApiClient.instance.processRecurring();
  } catch (error) {
    final never = offline && error is ApiException && error.statusCode == 0;
    if (never || !planUncertain(error)) rethrow;
    throw const PlanUnsure();
  }
  final Map<String, Recurring> now;
  try {
    now = {for (final item in await listRecurring()) item.id: item};
  } catch (_) {
    if (said > 0) return (posted: said, left: 0);
    throw const PlanUnsure();
  }
  final today = LedgerClock.today();
  var posted = 0;
  for (final item in seen.where((item) => item.missed(today))) {
    final last = parseDay(now[item.id]?.lastGenerated);
    if (last != null) posted += item.dueBetween(DateTime(0), last).length;
  }
  return (
    posted: max(said, posted),
    left: now.values.where((item) => item.missed(today)).length,
  );
}

/// 帳上這一筆寫成送出的樣子。
Map<String, dynamic> recurringBody(Recurring item) => {
  'type': item.type,
  'amount': originalAmount(item),
  'currency': item.currency,
  'fxRate': num.tryParse(item.fxRate) ?? 1,
  'fxFee': item.fxFee,
  'categoryId': item.categoryId,
  'accountId': item.accountId,
  'frequency': item.frequency,
  'startDate': item.startDate,
  'note': item.note,
  'excludeFromStats': item.excludeFromStats,
};

/// 兩邊不一樣的欄位，給使用者並排比較。匯率和手續費留空的由伺服器決定，不比。
List<PlanDifference> recurringDifferences(
  TxRefs refs,
  Map<String, dynamic> theirs,
  Map<String, dynamic> mine,
) {
  final today = LedgerClock.today();
  final rows = <(String, String Function(Map<String, dynamic> body))>[
    (
      trKey('dashboardTableAmount'),
      (body) => body['amount'] == null
          ? ''
          : planMoney(body['amount'] as num, currency: '${body['currency']}'),
    ),
    if (mine['fxRate'] != null)
      (
        trKey('mobileDynamicExchangeRateForCurrency', {
          'currency': mine['currency'],
        }),
        (body) => '${body['fxRate']}',
      ),
    if (mine['fxFee'] != null)
      (
        trKey('featuresRecurringFxFeeLabel'),
        (body) => planMoney(body['fxFee'] as num),
      ),
    (
      trKey('featuresRecurringFrequency'),
      (body) => frequencyName('${body['frequency']}'),
    ),
    (
      trKey('featuresRecurringStartDate'),
      (body) => switch (parseDay('${body['startDate']}')) {
        final day? => planDay(day, today),
        null => '',
      },
    ),
    (
      trKey('dashboardTableCategory'),
      (body) => refs.categoryPath('${body['categoryId'] ?? ''}'),
    ),
    (
      trKey('featuresCommonAccount'),
      (body) => refs.accountName('${body['accountId'] ?? ''}'),
    ),
    (trKey('uiAppPlanName'), (body) => '${body['note']}'),
    (
      trKey('featuresCommonExcludeFromStats'),
      (body) => trKey(
        body['excludeFromStats'] == true
            ? 'uiRecurringStatsOut'
            : 'uiRecurringStatsIn',
      ),
    ),
  ];
  String shown(String text) => text.isEmpty ? '—' : text;
  return [
    for (final (label, write) in rows)
      if (write(theirs) != write(mine))
        (label: label, theirs: shown(write(theirs)), mine: shown(write(mine))),
  ];
}

final recurringTable = PlanTable<Recurring>(
  list: listRecurring,
  idOf: (item) => item.id,
  version: (item) => item.updatedAt,
  bodyOf: recurringBody,
  same: sameRecurring,
  put: ApiClient.instance.updateRecurring,
  delete: ApiClient.instance.deleteRecurring,
);
