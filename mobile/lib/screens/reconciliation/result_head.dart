import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanText, planTwoColumns;
import '../settings/settings_parts.dart' show bigText;
import 'gap.dart';
import 'reconcile_parts.dart';
import 'statement_money.dart';

/// 結果頁的外框。平板把「銀行有」和「帳上有」左右並排，方便對照。
class ResultBody extends StatelessWidget {
  const ResultBody({
    super.key,
    required this.head,
    required this.left,
    required this.right,
    required this.foot,
    required this.onRefresh,
  });

  final List<Widget> head, foot;
  final Widget? left, right;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= planTwoColumns && !bigText(context);
      final width = wide ? ApLayout.content : ApLayout.form;
      final side = ((box.maxWidth - width) / 2).clamp(0.0, double.infinity);
      final children = [
        ...head,
        if (wide && left != null && right != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left!),
              const SizedBox(width: 16),
              Expanded(child: right!),
            ],
          )
        else ...[
          ?left,
          ?right,
        ],
        ...foot,
      ];
      return ApRefresh(
        onRefresh: onRefresh,
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            side + 16,
            8,
            side + 16,
            ApScaffold.bottomPadding(context),
          ),
          itemCount: children.length,
          separatorBuilder: (_, _) => const SizedBox(height: 16),
          itemBuilder: (_, index) => children[index],
        ),
      );
    },
  );
}

/// 最上面的結論：差多少、是哪一份明細、處理到哪裡。
class ResultHead extends StatelessWidget {
  const ResultHead({
    super.key,
    required this.session,
    required this.accountName,
    required this.foreign,
    required this.summary,
    required this.today,
    required this.done,
    required this.canWrite,
  });

  final ReconcileSession session;

  /// 帳戶還沒讀到或已經刪掉時是空字串。
  final String accountName;
  final GapSummary summary;

  /// 明細或帳戶是外幣，比的卻是台幣金額，差額不準。
  final bool foreign;
  final String today;
  final bool done, canWrite;

  String _headline() {
    final (:gap, known: _, :handled, :total) = summary;
    if (total == 0) return trKey('uiReconcileResultSame');
    if (gap == 0) {
      return handled == total
          ? trKey('uiReconcileResultSettled')
          : trKey('uiReconcileResultEvenBut', {'count': total - handled});
    }
    return trKey(gap < 0 ? 'uiReconcileResultLess' : 'uiReconcileResultMore', {
      'amount': exactMoney(gap.abs()),
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final body = ApType.body.copyWith(color: p.text2);
    final (gap: _, :known, :handled, :total) = summary;
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: PlanText(_headline, style: ApType.title),
          ),
          Text(
            [
              session.accountId.isEmpty
                  ? trKey('uiReconcileImportAllAccounts')
                  : accountName,
              if (session.from.isNotEmpty)
                periodText(session.from, session.to, today),
              session.filename,
            ].where((part) => part.isNotEmpty).join(' · '),
            style: body,
          ),
          if (foreign) Text(trKey('uiReconcileImportForeignHint'), style: body),
          if (known > 0)
            Text(
              trKey('uiReconcileResultKnown', {'count': known}),
              style: body,
            ),
          if (canWrite && total > 0) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                if (done) ...[
                  Icon(ApIcons.check, size: 20, color: p.income),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    done
                        ? trKey('uiReconcileResultFinished')
                        : trKey('uiReconcileResultProgress', {
                            'handled': handled,
                            'total': total,
                          }),
                    style: ApType.row.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            Text(
              trKey('uiReconcileResultDevice'),
              style: ApType.sub.copyWith(color: p.text2),
            ),
          ],
        ],
      ),
    );
  }
}

/// 「對上了」打開後的說明，和明細裡沒有拿來比對的紀錄。
class MatchedNote extends StatelessWidget {
  const MatchedNote(this.session, {super.key});

  final ReconcileSession session;

  @override
  Widget build(BuildContext context) {
    final style = ApType.body.copyWith(color: context.ap.text2);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Text(
            trKey('uiReconcileResultMatchedHint', {
              'statement': session.statementTotal,
              'ledger': session.ledgerTotal,
            }),
            style: style,
          ),
          if (session.skipped.isNotEmpty)
            Text(
              trKey('uiReconcileResultSkippedTypes', {
                'detail': [
                  for (final MapEntry(:key, :value) in session.skipped.entries)
                    '$key × $value',
                ].join('、'),
              }),
              style: style,
            ),
        ],
      ),
    );
  }
}
