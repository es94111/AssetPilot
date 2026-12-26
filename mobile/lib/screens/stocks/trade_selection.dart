import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../accounts/account_fields.dart' show currencyName;
import '../settings/confirm_dialog.dart';
import 'invest_models.dart';
import 'invest_store.dart';
import 'trade_filter.dart';
import 'trade_list.dart';
import 'trade_removal.dart';

/// 刪除選取的買賣：先說清楚幾筆、多少錢、會影響什麼，確認後在同一個視窗裡做完。
/// 沒有刪成時視窗留著說原因，選取也留著。
Future<void> deletePicked(
  BuildContext context,
  InvestStore store,
  TradeList list,
) async {
  final trades = list.picked;
  if (trades.isEmpty) return;
  final count = {'count': formatMoney(trades.length)};
  final removal = TradeRemoval(trades, ledgerId: list.ledgerId);
  // 刪除途中換了帳本時這一頁會重建，結果還是要說。
  final page = Navigator.of(context, rootNavigator: true).context;
  final done = await askAndRun(
    context,
    Confirmation(
      title: trKey('uiInvestTradesDeleteTitle', count),
      name: trKey('uiInvestTradesPicked', count),
      detail: pickedSums(trades).join('\n'),
      effects: [
        trKey('uiTxDelBody'),
        trKey('uiInvestDelTrade'),
        trKey('uiInvestTradesAllOrNone'),
      ],
      action: trKey('commonDelete'),
      run: removal.run,
    ),
  );
  if (!done) return;
  store.dropTrades({for (final trade in trades) trade.id});
  if (context.mounted) list.stop();
  if (page.mounted) apToast(page, trKey('uiInvestTradesDeleted', count));
}

/// 買進、賣出各多少，一種幣別一行。
List<String> pickedSums(List<StockTrade> trades) => [
  for (final (:currency, :bought, :sold, cost: _) in sumTrades(trades))
    [
      if (bought > 0)
        '${_side('uiAppStockBuy', currency)} ${_money(bought, currency)}',
      if (sold > 0)
        '${_side('uiAppStockSell', currency)} ${_money(sold, currency)}',
    ].join('　'),
];

String _side(String key, String currency) {
  final what = trKey(key);
  return currency == 'TWD'
      ? what
      : trKey('uiAppStockInCurrency', {
          'what': what,
          'currency': currencyName(currency).split(' ').first,
        });
}

/// 視窗裡的金額也跟著隱藏金額。
String _money(num value, String currency) =>
    amountsHidden.value ? hiddenAmount : formatMoney(value, currency: currency);

/// 多選時取代頁面標題：選了幾筆、買進與賣出各多少。
class TradePickTitle extends StatelessWidget {
  const TradePickTitle(this.trades, {super.key});

  final List<StockTrade> trades;

  @override
  Widget build(BuildContext context) {
    const title = ApType.title;
    return ConstrainedBox(
      // 和原本的標題一樣高，進多選時清單才不會上下跳。
      constraints: BoxConstraints(
        minHeight: MediaQuery.textScalerOf(context)
            .scale(title.fontSize! * title.height!),
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: MediaQuery.withClampedTextScaling(
          // 和導覽列一樣只放大一點，長的金額才放得下。
          maxScaleFactor: 1.3,
          child: Semantics(
            liveRegion: true,
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  trades.isEmpty
                      ? trKey('uiInvestTradesPickNone')
                      : trKey('uiInvestTradesPicked', {
                          'count': formatMoney(trades.length),
                        }),
                  style: ApType.section,
                ),
                for (final line in pickedSums(trades))
                  Text(
                    line,
                    style: ApType.sub.copyWith(color: context.ap.text2),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 多選時底部的「選取全部」和「刪除」。外觀和交易清單的 `TxSelectionBar` 相同。
class TradePickBar extends StatelessWidget {
  const TradePickBar({super.key, required this.list, required this.onDelete});

  final TradeList list;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final all = list.able.length, picked = list.picked.length;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Row(
            children: [
              for (final (icon, label, action, color) in [
                (
                  ApIcons.listChecks,
                  trKey('uiInvestTradesPickAll', {'count': formatMoney(all)}),
                  picked < all ? list.pickAll : null,
                  context.ap.text,
                ),
                (
                  ApIcons.trash2,
                  trKey('commonDelete'),
                  picked > 0 ? onDelete : null,
                  context.ap.danger,
                ),
              ])
                Expanded(child: _button(context, icon, label, action, color)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback? action,
    Color color,
  ) {
    final ink = action == null ? context.ap.text3 : color;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: action != null,
        child: InkWell(
          onTap: action,
          borderRadius: BorderRadius.circular(ApCorner.control),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: ink),
                const SizedBox(height: 2),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: ApType.sub.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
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

/// 列前面的勾選圓，大小和分類圖示相同。[able] 是 false 時這一筆不能選。
class PickMark extends StatelessWidget {
  const PickMark({super.key, required this.on, this.able = true});

  final bool on, able;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return SizedBox.square(
      dimension: 40,
      child: Center(
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on
                ? p.accent
                : able
                ? null
                : p.surface2,
            border: on
                ? null
                : Border.all(color: able ? p.lineStrong : p.line, width: 1.5),
          ),
          child: on ? Icon(ApIcons.check, size: 16, color: p.onAccent) : null,
        ),
      ),
    );
  }
}
