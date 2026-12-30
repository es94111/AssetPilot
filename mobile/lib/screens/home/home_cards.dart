import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_invites.dart';
import '../../ui/ui.dart';
import 'home_actions.dart';
import 'home_data.dart';

/// 首頁卡片標題的留白，比預設少 8，第一屏才放得下三筆交易。
const homeHeaderPadding = EdgeInsets.fromLTRB(16, 0, 4, 0);

/// 同一個區塊裡只有一小塊讀不到時的說明，其他內容不受影響。
class HomeSectionFailed extends StatelessWidget {
  const HomeSectionFailed({super.key, this.text, required this.onRetry});

  /// 沒給就寫「這一塊暫時讀不到」。
  final String? text;

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 4, 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          text ?? trKey('uiAppHomeFailed'),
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

/// 還在讀的兩行灰底。
class HomeLoadingLines extends StatelessWidget {
  const HomeLoadingLines({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
    child: ApSkeleton(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ApBone(width: 180, height: 18),
          SizedBox(height: 10),
          ApBone(width: 120),
        ],
      ),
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

/// 一件要處理的事怎麼寫。
({IconData icon, String text, String action}) todoText(
  HomeTodoKind kind,
  HomeTodo todo,
) => switch (kind) {
  HomeTodoKind.shortfall => (
    icon: ApIcons.triangleAlert,
    text: trKey('uiShellTodoShortfall', {
      'date': '${todo.shortfall!.month}/${todo.shortfall!.day}',
    }),
    action: trKey('uiHomeTodoLook'),
  ),
  HomeTodoKind.invites => (
    icon: ApIcons.mail,
    text: switch (LedgerInvites.instance.open) {
      [] => trKey('uiLedgersJoinUnverifiedTitle'),
      [final only] => trKey('uiHomeTodoInvite', {'ledger': only.ledgerName}),
      final some => trKey('uiShellTodoInvites', {'count': some.length}),
    },
    action: trKey('uiLedgersJoinLook'),
  ),
  HomeTodoKind.recurring => (
    icon: ApIcons.repeat,
    text: trKey('uiShellTodoRecurring', {'count': todo.recurring}),
    action: trKey('uiHomeTodoFix'),
  ),
  HomeTodoKind.invoices => (
    icon: ApIcons.receiptText,
    text: trKey('uiShellTodoInvoices', {'count': todo.invoices}),
    action: trKey('uiHomeTodoConfirm'),
  ),
  HomeTodoKind.uncategorized => (
    icon: ApIcons.tag,
    text: trKey('uiHomeTodoUncategorized', {'count': todo.uncategorized}),
    action: trKey('uiHomeTodoSort'),
  ),
};

/// 總資產少算了什麼；都有算到就是 null。帳戶頁用。
String? worthNote(HomeWorth worth) {
  final parts = [
    if (worth.missingRates.isNotEmpty)
      trKey('uiAppHomeNoRate', {'codes': worth.missingRates.join('、')}),
    if (worth.unpriced > 0)
      trKey('uiAppHomeUnpriced', {'count': worth.unpriced}),
  ];
  return parts.isEmpty ? null : parts.join('；');
}

/// 檢視者不能改，叫他去處理沒有用，只提醒餘額和別人寄給他的邀請。
/// [invites] 是要不要列出邀請，它和目前選哪本帳無關。
List<HomeTodoKind> todoKinds(
  HomeTodo todo, {
  required bool readOnly,
  required bool invites,
}) => [
  if (todo.shortfall != null) HomeTodoKind.shortfall,
  if (invites) HomeTodoKind.invites,
  if (!readOnly) ...[
    if (todo.recurring > 0) HomeTodoKind.recurring,
    if (todo.invoices > 0) HomeTodoKind.invoices,
    if (todo.uncategorized > 0) HomeTodoKind.uncategorized,
  ],
];

/// 圖示的顏色。邀請不是出錯，不用要留意的顏色。
Color todoInk(ApPalette p, HomeTodoKind kind) =>
    kind == HomeTodoKind.invites ? p.text2 : p.warn;

/// 待處理的一列：最急的那件，其他件數打開面板看。沒有事就不要放。
class HomeTodoRow extends StatelessWidget {
  const HomeTodoRow({
    super.key,
    required this.todo,
    required this.kinds,
    required this.actions,
  });

  final HomeTodo todo;

  /// [todoKinds] 的結果，至少一件。
  final List<HomeTodoKind> kinds;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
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
              ? () => actions.openTodos(todo)
              : () => actions.openTodo(kinds.first, todo),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: Row(
              children: [
                Icon(first.icon, size: 20, color: todoInk(p, kinds.first)),
                const SizedBox(width: 10),
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    children: [
                      Text(first.text, style: ApType.row),
                      if (more > 0)
                        Text(
                          trKey('uiHomeTodoMore', {'count': more}),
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
