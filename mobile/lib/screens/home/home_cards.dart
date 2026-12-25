import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../transactions_screen.dart' show CashFlowType;
import 'home_actions.dart';
import 'home_data.dart';

/// 首頁卡片標題的留白，比預設少 8，第一屏才放得下三筆交易。
const homeHeaderPadding = EdgeInsets.fromLTRB(16, 0, 4, 0);

/// 同一個區塊裡只有一小塊讀不到時的說明，其他內容不受影響。
class HomeSectionFailed extends StatelessWidget {
  const HomeSectionFailed({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 4, 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          trKey('uiAppHomeFailed'),
          style: ApType.body.copyWith(color: context.ap.text2),
        ),
        ApButton.text(label: trKey('uiAppRetry'), onPressed: onRetry),
      ],
    ),
  );
}

/// 沒有內容時的一句話，配一個文字按鈕。
class HomeEmptyLine extends StatelessWidget {
  const HomeEmptyLine(this.text, {super.key, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 4, 12),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Text(
            text,
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
        ),
        if (action != null) ApButton.text(label: action!, onPressed: onAction),
      ],
    ),
  );
}

/// 更新失敗時，說明畫面上是什麼時候的資料。
class HomeStaleNotice extends StatelessWidget {
  const HomeStaleNotice({super.key, required this.text, this.onRetry});

  final String text;

  /// 正在更新時是 null。
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final message = Text(text, style: ApType.body.copyWith(color: p.text2));
    final retry = onRetry == null
        ? null
        : ApButton.text(label: trKey('uiAppRetry'), onPressed: onRetry);
    return Semantics(
      liveRegion: true,
      child: ApCard(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: ApLayout.touch),
          child: Row(
            children: [
              Icon(
                onRetry == null ? ApIcons.refreshCw : ApIcons.cloudOff,
                size: 20,
                color: p.text2,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: stacked && retry != null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [message, retry],
                      )
                    : message,
              ),
              if (!stacked) ?retry,
            ],
          ),
        ),
      ),
    );
  }
}

/// 大數字下面的小卡。手機兩格，寬的時候四格。
class HomeSummaryCard extends StatelessWidget {
  const HomeSummaryCard({super.key, required this.data, required this.actions});

  final HomeData data;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final income = _Cell(
      label: trKey('featuresCommonIncome'),
      value: data.income,
      onTap: () => actions.openCashFlow(CashFlowType.income),
    );
    final expense = _Cell(
      label: trKey(
        data.current ? 'uiAppHomeMonthExpense' : 'featuresCommonExpense',
      ),
      value: data.expense,
      onTap: () => actions.openCashFlow(CashFlowType.expense),
    );
    final net = _Cell(
      label: trKey(data.current ? 'uiRouteBalance' : 'uiAppHomeBalance'),
      value: data.net,
      onTap: actions.openBreakdown,
    );
    final worth = _Cell(
      label: trKey('uiAppHomeNetWorth'),
      value: data.worth.total,
      // 少算了什麼寫在下面的總資產卡片，這裡放不下。
      note: data.worth.complete ? null : trKey('uiAppHomePartial'),
      onTap: actions.openAccounts,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final cells = !data.current
            ? [income, expense]
            : box.maxWidth >= ApLayout.tablet && scale < 1.3
            ? [income, expense, net, worth]
            : data.budget == null
            // 大數字已經是本月結餘，這裡改放支出。
            ? [expense, worth]
            : [net, worth];
        final line = context.ap.line;
        return ApCard(
          padding: EdgeInsets.zero,
          child: scale >= 1.4
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, cell) in cells.indexed) ...[
                      if (index > 0)
                        Divider(
                          height: 1,
                          color: line,
                          indent: 16,
                          endIndent: 16,
                        ),
                      cell,
                    ],
                  ],
                )
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, cell) in cells.indexed) ...[
                        if (index > 0)
                          VerticalDivider(
                            width: 1,
                            color: line,
                            indent: 9,
                            endIndent: 9,
                          ),
                        Expanded(child: cell),
                      ],
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// 總資產少算了什麼；都有算到就是 null。
String? worthNote(HomeWorth worth) {
  final parts = [
    if (worth.missingRates.isNotEmpty)
      trKey('uiAppHomeNoRate', {'codes': worth.missingRates.join('、')}),
    if (worth.unpriced > 0)
      trKey('uiAppHomeUnpriced', {'count': worth.unpriced}),
  ];
  return parts.isEmpty ? null : parts.join('；');
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.label,
    required this.value,
    required this.onTap,
    this.note,
  });

  final String label;
  final num value;
  final String? note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 8, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: ApType.sub.copyWith(color: p.text2)),
                const SizedBox(height: 2),
                SizedBox(width: double.infinity, child: _FitAmount(value)),
                if (note != null)
                  Text(note!, style: ApType.sub.copyWith(color: p.warn)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 20 級的金額。`ApMoney` 的 `fit` 要 `LayoutBuilder`，不能放進要量高度的地方，
/// 所以放不下時改成整個縮小。
class _FitAmount extends StatelessWidget {
  const _FitAmount(this.value);

  final num value;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: ApMoney(
      value,
      style: ApType.section.copyWith(
        fontSize: 21,
        height: 28 / 21,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// 一件要處理的事怎麼寫。
({IconData icon, String text, String action}) todoText(
  HomeTodoKind kind,
  HomeTodo todo,
) => switch (kind) {
  HomeTodoKind.shortfall => (
    icon: ApIcons.triangleAlert,
    text: trKey('uiAppHomeShortfall', {
      'date': '${todo.shortfall!.month}/${todo.shortfall!.day}',
    }),
    action: trKey('uiAppHomeShortfallDo'),
  ),
  HomeTodoKind.recurring => (
    icon: ApIcons.repeat,
    text: trKey('uiAppHomeRecurring', {'count': todo.recurring}),
    action: trKey('uiAppHomeRecurringDo'),
  ),
  HomeTodoKind.invoices => (
    icon: ApIcons.receiptText,
    text: trKey('uiAppHomeInvoices', {'count': todo.invoices}),
    action: trKey('uiAppHomeInvoicesDo'),
  ),
  HomeTodoKind.uncategorized => (
    icon: ApIcons.tag,
    text: trKey('uiAppHomeUncategorized', {'count': todo.uncategorized}),
    action: trKey('uiAppHomeUncategorizedDo'),
  ),
};

List<HomeTodoKind> todoKinds(HomeTodo todo) => [
  if (todo.shortfall != null) HomeTodoKind.shortfall,
  if (todo.recurring > 0) HomeTodoKind.recurring,
  if (todo.invoices > 0) HomeTodoKind.invoices,
  if (todo.uncategorized > 0) HomeTodoKind.uncategorized,
];

/// 待處理的一列：最急的那件，其他件數打開面板看。沒有事就不要放。
class HomeTodoRow extends StatelessWidget {
  const HomeTodoRow({super.key, required this.todo, required this.actions});

  final HomeTodo todo;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final kinds = todoKinds(todo);
    final first = todoText(kinds.first, todo);
    // 不只一件時整列打開清單，一列只有一個去處。
    final more = kinds.length - 1;
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final action = Text(
      more > 0 ? trKey('uiAppHomeAll') : first.action,
      style: ApType.body.copyWith(
        color: p.accentText,
        fontWeight: FontWeight.w600,
      ),
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: ApCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          onTap: more > 0
              ? actions.openTodos
              : () => actions.openTodo(kinds.first),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: Row(
              children: [
                Icon(first.icon, size: 20, color: p.warn),
                const SizedBox(width: 10),
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    children: [
                      Text(first.text, style: ApType.row),
                      if (more > 0)
                        Text(
                          trKey('uiAppHomeTodoMore', {'count': more}),
                          style: ApType.sub.copyWith(color: p.text2),
                        ),
                      if (stacked) action,
                    ],
                  ),
                ),
                if (!stacked) ...[const SizedBox(width: 12), action],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
