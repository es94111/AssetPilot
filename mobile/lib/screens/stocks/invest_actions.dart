import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../offline/connectivity_service.dart';
import '../../ui/ui.dart';
import '../add/ledger_pin.dart';
import '../add/plain_error.dart';
import 'dividend_form_screen.dart';
import 'invest_models.dart';
import 'invest_store.dart';
import 'invest_text.dart';
import 'plan_form_screen.dart';
import 'record_saver.dart';
import 'recurring_plan.dart';
import 'stock_form_screen.dart';
import 'trade_form_screen.dart';

/// 表單蓋住底部導覽，鍵盤和「存好」才放得下。
Future<T?> _open<T>(BuildContext context, Widget page) =>
    Navigator.of(context, rootNavigator: true).push<T>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => page),
    );

List<Holding> _stocks(InvestStore store) =>
    store.portfolio.data?.stocks ?? const [];

Future<void> addStock(BuildContext context, InvestStore store) async {
  final id = await _open<String>(context, const StockFormScreen());
  if (id != null) unawaited(store.refresh());
}

Future<void> recordTrade(
  BuildContext context,
  InvestStore store, {
  Holding? stock,
  bool sell = false,
}) => _open<bool>(
  context,
  TradeFormScreen(stocks: _stocks(store), stock: stock, sell: sell),
);

Future<void> recordDividend(
  BuildContext context,
  InvestStore store, {
  Holding? stock,
}) => _open<bool>(
  context,
  DividendFormScreen(stocks: _stocks(store), stock: stock),
);

Future<void> addPlan(
  BuildContext context,
  InvestStore store, {
  Holding? stock,
}) => _open<bool>(
  context,
  PlanFormScreen(stocks: _stocks(store), stock: stock),
);

void _explain(BuildContext context, String message) =>
    apToast(context, message, kind: ApToastKind.plain);

/// 打開一筆買賣來修改。配股與再投資的買進要從股利改。
Future<void> openTrade(
  BuildContext context,
  InvestStore store,
  StockTrade trade,
) async {
  if (store.readOnly) return;
  if (trade.fromDividend) {
    store.need([store.dividends]);
    final dividend = store.dividends.data
        ?.where((d) => d.id == trade.dividendId)
        .firstOrNull;
    if (dividend == null) {
      return _explain(context, investText('FromDividendHint'));
    }
    return openDividend(context, store, dividend);
  }
  await _open<bool>(
    context,
    TradeFormScreen(
      stocks: _stocks(store),
      stock: store.stock(trade.stockId),
      existing: trade,
    ),
  );
}

Future<void> openDividend(
  BuildContext context,
  InvestStore store,
  StockDividend dividend,
) async {
  if (store.readOnly) return;
  await _open<bool>(
    context,
    DividendFormScreen(
      stocks: _stocks(store),
      stock: store.stock(dividend.stockId),
      existing: dividend,
    ),
  );
}

Future<void> openPlan(
  BuildContext context,
  InvestStore store,
  RecurringPlan plan,
) async {
  if (store.readOnly) return;
  await _open<bool>(
    context,
    PlanFormScreen(
      stocks: _stocks(store),
      stock: store.stock(plan.stockId),
      existing: plan,
    ),
  );
}

/// 頂欄的＋：這一區能記的都在這裡。
Future<void> showInvestAdd(BuildContext context, InvestStore store) async {
  final portfolio = store.portfolio.data;
  final any = portfolio?.stocks.isNotEmpty ?? false;
  final picked = await apShowSheet<String>(
    context,
    title: investText('AddTitle'),
    builder: (context) => Column(
      children: [
        for (final (name, icon) in [
          if (any) ...[
            ('RecordBuy', ApIcons.plus),
            if (portfolio!.held.isNotEmpty) ('RecordSell', ApIcons.minus),
            ('RecordDividend', ApIcons.coins),
            ('AddPlan', ApIcons.repeat),
          ],
          ('AddStock', ApIcons.chartLine),
        ])
          ApRow(
            leading: ApIconBadge(icon: icon),
            title: investText(name == 'AddStock' ? 'AddOnly' : name),
            subtitle: name == 'AddStock' ? investText('AddStockHint') : null,
            onTap: () => Navigator.pop(context, name),
          ),
        const SizedBox(height: 8),
      ],
    ),
  );
  if (picked == null || !context.mounted) return;
  await switch (picked) {
    'RecordBuy' => recordTrade(context, store),
    'RecordSell' => recordTrade(context, store, sell: true),
    'RecordDividend' => recordDividend(context, store),
    'AddPlan' => addPlan(context, store),
    _ => addStock(context, store),
  };
}

// ── 一檔股票 ─────────────────────────────────────────────────

Future<void> openStockMenu(
  BuildContext context,
  InvestStore store,
  Holding stock,
) async {
  final picked = await apShowSheet<String>(
    context,
    title: stock.name,
    builder: (context) => Column(
      children: [
        for (final (name, icon) in [
          if (!stock.delisted) ('UpdatePrices', ApIcons.refreshCw),
          ('AddPlan', ApIcons.repeat),
          ('EditStock', ApIcons.pencil),
          (stock.delisted ? 'Relist' : 'MarkDelisted', ApIcons.ban),
          ('DeleteStock', ApIcons.trash2),
        ])
          ApRow(
            leading: ApIconBadge(icon: icon),
            title: investText(name),
            subtitle: name == 'MarkDelisted' ? investText('DelistHint') : null,
            onTap: () => Navigator.pop(context, name),
          ),
        const SizedBox(height: 8),
      ],
    ),
  );
  if (picked == null || !context.mounted) return;
  switch (picked) {
    case 'EditStock':
      await _open<String>(context, StockFormScreen(existing: stock));
    case 'UpdatePrices':
      await updatePrices(context, [stock]);
    case 'AddPlan':
      await addPlan(context, store, stock: stock);
    case 'DeleteStock':
      await _deleteStock(context, store, stock);
    default:
      await setDelisted(context, stock, !stock.delisted);
  }
}

/// 標記下市，或恢復追蹤。回傳有沒有改好。
Future<bool> setDelisted(
  BuildContext context,
  Holding stock,
  bool delisted, {
  LedgerPin? pin,
}) => _change(
  context,
  () => ApiClient.instance.batchUpdateStockPrices([
    {
      'stockId': stock.id,
      // 沒有股價時不送，才不會存成 0。
      if (stock.priced) 'currentPrice': stock.price,
      'delisted': delisted,
    },
  ]),
  () async => Portfolio.fromJson(
    await ApiClient.instance.stocks(),
  ).byId[stock.id]?.delisted == delisted,
  investText(delisted ? 'DelistedDone' : 'RelistedDone', {'name': stock.name}),
  pin: pin,
);

Future<void> _deleteStock(
  BuildContext context,
  InvestStore store,
  Holding stock,
) async {
  final trades = store.tradesOf(stock.id).length;
  final dividends = store.dividendsOf(stock.id).length;
  final read = store.trades.data != null && store.dividends.data != null;
  final sure = await apConfirm(
    context,
    title: investText('DeleteStockTitle', {'name': stock.name}),
    message: read
        ? investText('DeleteStockHint', {
            'trades': trades,
            'dividends': dividends,
          })
        : investText('DeleteStockAll'),
    confirmLabel: trKey('commonDelete'),
    danger: true,
  );
  if (!sure || !context.mounted) return;
  await _change(
    context,
    () => ApiClient.instance.deleteStock(stock.id),
    () async => !Portfolio.fromJson(
      await ApiClient.instance.stocks(),
    ).byId.containsKey(stock.id),
    trKey('mobileLegacyDeleted'),
  );
}

/// 不用表單的修改：做完用提示說結果，不確定時照實說。
Future<bool> _change(
  BuildContext context,
  Future<void> Function() send,
  Future<bool> Function() verify,
  String done, {
  LedgerPin? pin,
}) async {
  final ledger = pin ?? LedgerPin();
  final saver = RecordSaver(ledger);
  final messenger = Navigator.of(context, rootNavigator: true).context;
  final ok = await saver.change(send, verify);
  final text = ok ? done : saver.notice;
  saver.dispose();
  if (pin == null) ledger.close();
  if (messenger.mounted && text != null) {
    apToast(
      messenger,
      text,
      kind: ok ? ApToastKind.success : ApToastKind.error,
    );
  }
  return ok;
}

/// 暫停或恢復定期定額。API 是「切換」，所以沒收到回應時先看現在的狀態。
Future<bool> setPlanActive(
  BuildContext context,
  RecurringPlan plan,
  bool active,
) => _change(
  context,
  () async {
    final reply = await ApiClient.instance.toggleStockRecurring(plan.id);
    // 別的地方剛好也按過，切成相反的了，再切回來。
    if (reply['isActive'] is bool && reply['isActive'] != active) {
      await ApiClient.instance.toggleStockRecurring(plan.id);
    }
  },
  () async => jsonRows(
    await ApiClient.instance.stockRecurring(),
    RecurringPlan.fromJson,
  ).any((p) => p.id == plan.id && p.active == active),
  investText(active ? 'PlanResumed' : 'PlanPaused', {
    'name': plan.name.isEmpty ? plan.symbol : plan.name,
  }),
);

/// 向證交所等來源查 [stocks] 的最新股價並存起來。下市的不查，查不到的保留原本的。
Future<void> updatePrices(BuildContext context, List<Holding> stocks) async {
  final api = ApiClient.instance;
  final pin = LedgerPin();
  final messenger = Navigator.of(context, rootNavigator: true).context;
  final wanted = [
    for (final s in stocks)
      if (!s.delisted) s,
  ];
  var text = investText('NothingToUpdate');
  var kind = ApToastKind.plain;
  try {
    if (wanted.isNotEmpty) {
      final done = await pin.run(() async {
        final json = await api.batchFetchStockPrices([
          for (final s in wanted) s.id,
        ]);
        final updates = {
          for (final r in jsonRows(json['results'], (row) => row))
            if (r['status'] == 'ok')
              if (jsonNumber(r['currentPrice']) case final price? when price > 0)
                jsonText(r['stockId']): price,
        };
        if (updates.isNotEmpty) {
          await api.batchUpdateStockPrices([
            for (final MapEntry(:key, :value) in updates.entries)
              {'stockId': key, 'currentPrice': value},
          ]);
        }
        return updates.keys.toSet();
      });
      final failed = [
        for (final s in wanted)
          if (!done.contains(s.id)) s.name,
      ];
      final names = [
        failed.take(5).join('、'),
        if (failed.length > 5) investText('AndMore', {'count': failed.length}),
      ].join();
      kind = failed.isEmpty ? ApToastKind.success : ApToastKind.error;
      text = failed.isEmpty
          ? investText('PricesUpdated', {'count': done.length})
          : done.isEmpty
          ? investText('PricesNone', {'names': names})
          : investText('PricesPartly', {'count': done.length, 'names': names});
    }
  } catch (error) {
    kind = ApToastKind.error;
    text = !ConnectivityService.instance.online
        ? investText('PricesOffline')
        : RecordSaver.refused(error)
        ? plainError(error)
        : investText('PricesFailed');
  } finally {
    pin.close();
  }
  if (messenger.mounted) apToast(messenger, text, kind: kind);
}
