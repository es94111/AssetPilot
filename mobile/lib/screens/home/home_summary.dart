import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../transactions_screen.dart' show CashFlowType;
import 'home_actions.dart';
import 'home_data.dart';
import 'home_worth.dart';

/// 大數字下面的小卡。手機兩格，寬的時候列出收入、支出、結餘和總資產。
class HomeSummaryCard extends StatelessWidget {
  const HomeSummaryCard({
    super.key,
    required this.data,
    required this.current,
    required this.worth,
    required this.actions,
  });

  /// 還在讀的時候是 null。
  final HomeData? data;

  /// 看的是不是本月。
  final bool current;

  /// 總資產這一塊關掉時是 null，這裡也不寫。
  final HomeWorth? worth;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final data = this.data;
    final income = _Cell(
      label: trKey(current ? 'uiHomeBalanceIncome' : 'uiHomeBalanceIncomePast'),
      value: data?.income,
      onTap: () => actions.openCashFlow(CashFlowType.income),
    );
    final expense = _Cell(
      label: trKey(
        current ? 'uiHomeBalanceExpense' : 'uiHomeBalanceExpensePast',
      ),
      value: data?.expense,
      onTap: () => actions.openCashFlow(CashFlowType.expense),
    );
    final net = _Cell(
      label: trKey(current ? 'uiHomeBalanceNet' : 'uiAppHomeBalance'),
      value: data?.net,
      onTap: actions.openBreakdown,
    );
    final total = worth == null
        ? null
        : _Cell(
            label: trKey('uiAppHomeNetWorth'),
            value: worth!.total,
            onTap: actions.openAccounts,
          );
    // 過去的月份或沒有預算時，大數字已經是結餘，這裡改放支出。
    final plain = !current || (data != null && data.budget == null);
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final cells = box.maxWidth >= ApLayout.tablet && scale < 1.3
            ? [income, expense, net, ?total]
            : total != null
            ? [plain ? expense : net, total]
            : [plain ? income : net, expense];
        final line = context.ap.line;
        return ApCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (scale >= 1.4)
                Column(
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
              else
                IntrinsicHeight(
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
              if (worth case final worth? when !worth.complete)
                HomeWorthMissing(worth: worth, actions: actions),
            ],
          ),
        );
      },
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.label, required this.value, required this.onTap});

  final String label;

  /// 還在讀的時候是 null。
  final num? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: value == null ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 8, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: ApType.sub.copyWith(color: p.text2)),
                const SizedBox(height: 2),
                SizedBox(
                  width: double.infinity,
                  child: value == null
                      ? const _WaitingAmount()
                      : _FitAmount(value!),
                ),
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

/// 還在讀的金額，和 [_FitAmount] 一樣高。
class _WaitingAmount extends StatelessWidget {
  const _WaitingAmount();

  @override
  Widget build(BuildContext context) => ApSkeleton(
    child: SizedBox(
      height: MediaQuery.textScalerOf(context).scale(28),
      child: const Align(
        alignment: AlignmentDirectional.centerStart,
        child: ApBone(width: 96, height: 20),
      ),
    ),
  );
}
