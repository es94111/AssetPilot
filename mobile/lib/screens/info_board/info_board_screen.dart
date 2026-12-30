import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart';
import '../transaction_form_screen.dart';
import 'board_model.dart';
import 'board_rows.dart';
import 'board_sheet.dart';
import 'board_source.dart';
import 'board_table.dart';

/// 年度月表：今年存下多少、每月的收支、每月的資產與負債。
///
/// 一律是登入者本人的個人帳本，換帳本也不會變，所以標題不寫帳本名稱。
class InfoBoardScreen extends StatefulWidget {
  const InfoBoardScreen({super.key});

  @override
  State<InfoBoardScreen> createState() => _InfoBoardScreenState();
}

class _InfoBoardScreenState extends State<InfoBoardScreen> {
  final _source = BoardSource();

  @override
  void initState() {
    super.initState();
    _source.start();
  }

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiShellTabsYearly'),
    actions: const [ApHideAmountsButton()],
    body: ListenableBuilder(
      // 表格的欄寬跟著隱藏金額變。
      listenable: Listenable.merge([_source, amountsHidden]),
      builder: (context, _) => LayoutBuilder(builder: _body),
    ),
  );

  Widget _body(BuildContext context, BoxConstraints box) {
    final side = ((box.maxWidth - ApLayout.content) / 2).clamp(
      0.0,
      double.infinity,
    );
    // 橫放時避開瀏海。
    final inset = MediaQuery.paddingOf(context);
    final left = side + 16 + inset.left, right = side + 16 + inset.right;
    final width = box.maxWidth - left - right;
    final board = _source.data;
    final parts = [
      if (board == null)
        SliverToBoxAdapter(
          child: _source.error == null
              ? const _Loading()
              : PlanFailed(error: _source.error, onRetry: _source.load),
        )
      else ...[
        if (_source.error != null)
          SliverToBoxAdapter(
            child: PlanStale(
              error: _source.error,
              at: _source.savedAt,
              onRetry: _source.loading ? null : _source.load,
            ),
          ),
        if (!board.recorded)
          SliverToBoxAdapter(child: _empty())
        else ...[
          SliverToBoxAdapter(
            child: _Hero(
              board: board,
              wide:
                  width >= planTwoColumns &&
                  MediaQuery.textScalerOf(context).scale(16) < 22,
            ),
          ),
          for (final table in [
            flowTable(board),
            stockTable(board, asking: _source.asking),
          ])
            BoardTable(
              key: ValueKey('${board.year}/${table.title}'),
              data: table,
              width: width,
              onOpen: (row) => unawaited(showBoardRow(context, table, row)),
            ),
        ],
      ],
    ];
    return ApRefresh(
      onRefresh: _source.load,
      child: CustomScrollView(
        key: const PageStorageKey('info-board'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          for (final part in parts)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(left, 8, right, 12),
              sliver: part,
            ),
          SliverToBoxAdapter(
            child: SizedBox(height: ApScaffold.bottomPadding(context)),
          ),
        ],
      ),
    );
  }

  Widget _empty() {
    // 這一頁是個人帳本。正在看共用帳本時，記一筆會記到別本去。
    final able = ApiClient.instance.isPersonalLedger;
    return ApCard(
      child: ApEmptyState(
        title: trKey('uiBoardEmpty'),
        message: trKey('uiBoardEmptyHint'),
        actionLabel: able ? trKey('uiHomeWelcomeAdd') : null,
        onAction: () => unawaited(
          Navigator.of(context, rootNavigator: true).push<bool>(
            ApPageRoute(
              fullscreenDialog: true,
              builder: (_) => const TransactionFormScreen(),
            ),
          ),
        ),
      ),
    );
  }
}

/// 先講答案：今年到現在存下多少、占收入幾成，和每月的長條圖。
class _Hero extends StatelessWidget {
  const _Hero({required this.board, required this.wide});

  final Board board;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final overspent = board.net.total < 0;
    final small = ApType.sub.copyWith(color: p.text2);
    Widget fact(String label, num value, ApFlow flow) => MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: small),
          ApMoney.flow(value, flow, style: ApType.amountMid),
        ],
      ),
    );
    final answer = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              trKey(overspent ? 'uiBoardOverspent' : 'uiBoardSaved', {
                'year': board.year,
              }),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ),
          ApMoney.hero(board.net.total.abs(), key: const ValueKey('board-net')),
          Text(
            board.savingYear == null
                ? trKey('uiBoardNoIncome')
                : overspent
                ? trKey('uiBoardSpentMore')
                : trKey('uiBoardRate', {'rate': ratioText(board.savingYear)}),
            style: ApType.row.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 36,
            runSpacing: 8,
            children: [
              fact(
                trKey(
                  board.dividends > 0
                      ? 'uiBoardIncomeWithDividends'
                      : 'uiChartIncome',
                ),
                board.income.total,
                ApFlow.income,
              ),
              fact(
                trKey('uiChartExpense'),
                board.expense.total,
                ApFlow.expense,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(trKey('uiBoardPersonal'), style: small),
        ],
      ),
    );
    final months = [for (var i = 0; i <= board.last; i++) i];
    final chart = ApCard(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      child: ApBars(
        labels: [
          for (final month in months)
            trKey('uiChartMonth', {'month': month + 1}),
        ],
        titles: [
          for (final month in months)
            trKey('uiReportsWhenMonthOfYear', {
              'year': board.year,
              'month': month + 1,
            }),
        ],
        series: [
          ApBarSeries(
            name: trKey('uiChartIncome'),
            values: [for (final month in months) board.income.values[month]],
          ),
          ApBarSeries(
            name: trKey('uiChartExpense'),
            values: [for (final month in months) board.expense.values[month]],
          ),
        ],
        extra: (
          name: trKey('uiChartNet'),
          of: (month) => board.net.values[month],
        ),
        heading: trKey('uiBoardChart'),
        summary:
            '${trKey('uiReportsWhenMonthOfYear', {'year': board.year, 'month': board.last + 1})}・'
            '${trKey('uiChartNet')} ${formatMoney(board.net.values[board.last]!)}',
        height: 190,
        highlight: board.last,
        hidden: amountsHidden.value,
      ),
    );
    return wide
        ? Row(
            children: [
              Expanded(flex: 5, child: answer),
              const SizedBox(width: 24),
              Expanded(flex: 7, child: chart),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [answer, const SizedBox(height: 18), chart],
          );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const ApSkeleton(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ApBone(width: 120),
        SizedBox(height: 14),
        ApBone(width: 220, height: 40, radius: 10),
        SizedBox(height: 28),
        ApCard(child: ApBone(height: 220, radius: 12)),
        SizedBox(height: 20),
        ApCard(child: ApBone(height: 420, radius: 12)),
      ],
    ),
  );
}
