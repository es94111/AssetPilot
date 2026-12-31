import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_pages.dart';
import '../../ui/ui.dart';
import '../home/home_cards.dart' show HomeStaleNotice;
import '../ledger_title.dart' show OtherLedgerNote;
import 'plan_source.dart';

/// 清單的寬度。內容多時平板分兩欄，否則置中，字才不會拉得太開。
const planTwoColumns = 700.0;

/// 一頁共同的外框：第一次讀取的骨架、讀不到、更新失敗的說明、下拉更新。
class PlanBody<T> extends StatefulWidget {
  const PlanBody({
    super.key,
    required this.source,
    required this.storage,
    required this.builder,
    this.header,
  });

  final PlanSource<T> source;

  /// 切換分頁時用這個名稱記住捲到哪裡。
  final String storage;

  /// 還沒讀到內容時也要看得到的部分，例如月份。
  final Widget? header;

  /// 由上到下的內容，寬度由 [PlanBody] 決定。
  final List<Widget> Function(BuildContext context, T data, bool wide) builder;

  @override
  State<PlanBody<T>> createState() => _PlanBodyState<T>();
}

class _PlanBodyState<T> extends State<PlanBody<T>> {
  @override
  void initState() {
    super.initState();
    widget.source.start();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.source,
      ApiClient.instance.activeLedgerReadOnlyChanges,
    ]),
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final source = widget.source;
        final data = source.data;
        final wide =
            box.maxWidth >= planTwoColumns &&
            MediaQuery.textScalerOf(context).scale(16) < 22;
        final width = wide ? ApLayout.content : ApLayout.form;
        final children = [
          if (data == null) ?widget.header,
          if (data == null && source.error != null)
            PlanFailed(error: source.error, onRetry: source.load)
          else if (data == null)
            ApCard(child: ApSkeleton.rows(count: 5))
          else ...[
            if (source.error != null)
              PlanStale(
                error: source.error,
                at: source.savedAt,
                onRetry: source.loading ? null : source.load,
              ),
            ...widget.builder(context, data, wide),
          ],
        ];
        final side = ((box.maxWidth - width) / 2).clamp(0.0, double.infinity);
        return ApRefresh(
          onRefresh: source.load,
          child: ListView.separated(
            key: PageStorageKey(widget.storage),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              side + 16,
              12,
              side + 16,
              ApScaffold.bottomPadding(context),
            ),
            itemCount: children.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (_, index) => children[index],
          ),
        );
      },
    ),
  );
}

/// 平板的一欄，卡片的間隔和 [PlanBody] 相同。
class PlanColumn extends StatelessWidget {
  const PlanColumn(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, child) in children.indexed) ...[
        if (index > 0) const SizedBox(height: 12),
        child,
      ],
    ],
  );
}

/// 第一次就讀不到。
class PlanFailed extends StatelessWidget {
  const PlanFailed({super.key, required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final offline = planOffline(error);
    final denied =
        error is ApiException && (error! as ApiException).statusCode == 403;
    if (error case ApiException(serverOld: true)) {
      return ApErrorState(
        title: trKey('uiAppOldServerTitle'),
        message: trKey('uiAppOldServerBody'),
        onRetry: onRetry,
      );
    }
    return ApErrorState(
      title: trKey(
        offline
            ? 'uiAppPlanOffline'
            : denied
            ? 'uiAppPlanDenied'
            : 'uiAppPlanServer',
      ),
      message: trKey(
        offline
            ? 'uiAppPlanOfflineBody'
            : denied
            ? 'uiAppPlanDeniedBody'
            : 'uiAppPlanServerBody',
      ),
      onRetry: onRetry,
    );
  }
}

/// 更新失敗，畫面上是之前的內容。
class PlanStale extends StatelessWidget {
  const PlanStale({
    super.key,
    required this.error,
    required this.at,
    required this.onRetry,
  });

  final Object? error;
  final DateTime? at;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final time = at ?? DateTime.now();
    return HomeStaleNotice(
      text: trKey(planOffline(error) ? 'uiAppHomeOffline' : 'uiAppHomeStale', {
        'time':
            '${time.hour.toString().padLeft(2, '0')}:'
            '${time.minute.toString().padLeft(2, '0')}',
      }),
      onRetry: onRetry,
    );
  }
}

/// 金額寫在句子裡時，隱藏金額也要有效。
String planMoney(num value, {String currency = 'TWD'}) =>
    amountsHidden.value ? hiddenAmount : formatMoney(value, currency: currency);

/// 句子裡有金額的文字，切換隱藏金額時會重畫。
class PlanText extends StatelessWidget {
  const PlanText(this.text, {super.key, this.style, this.align});

  /// 用 [planMoney] 寫金額。
  final String Function() text;
  final TextStyle? style;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: amountsHidden,
    builder: (context, hidden, _) {
      final words = text();
      return Text(
        words,
        style: style,
        textAlign: align,
        semanticsLabel: hidden
            ? words.replaceAll(hiddenAmount, trKey('uiAppAmountHidden'))
            : null,
      );
    },
  );
}

/// 一行「名稱　內容」，字放大時內容換到下一行。
class PlanFact extends StatelessWidget {
  const PlanFact(this.label, this.value, {super.key});

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(vertical: 8),
      alignment: AlignmentDirectional.centerStart,
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          children: [
            Text(label, style: ApType.body.copyWith(color: context.ap.text2)),
            DefaultTextStyle.merge(
              style: ApType.body.copyWith(fontWeight: FontWeight.w600),
              child: value,
            ),
          ],
        ),
      ),
    ),
  );
}

/// 全畫面的表單：標題、內容、底部一個大按鈕。存的時候整頁鎖住。
class PlanForm extends StatelessWidget {
  const PlanForm({
    super.key,
    required this.title,
    required this.saveLabel,
    required this.onSave,
    required this.busy,
    required this.dirty,
    required this.children,
    this.ledgerId,
    this.error,
    this.onDelete,
    this.scroll,
  });

  final String title;
  final String saveLabel;
  final VoidCallback? onSave;
  final bool busy;

  /// 改過還沒存，離開前要問。
  final bool Function() dirty;
  final List<Widget> children;

  /// 會存到哪一本帳。和帳本無關的表單不用給。
  final String? ledgerId;

  /// 沒存成的原因。
  final String? error;
  final VoidCallback? onDelete;
  final ScrollController? scroll;

  static Future<bool> leave(BuildContext context) => apConfirm(
    context,
    title: trKey('uiAppPlanLeave'),
    message: trKey('uiAppPlanLeaveBody'),
    confirmLabel: trKey('uiAppPlanLeaveDo'),
    cancelLabel: trKey('uiAddKeepEditing'),
    danger: true,
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) async {
      if (popped || busy) return;
      if (dirty() && !await leave(context)) return;
      if (context.mounted) Navigator.of(context).pop();
    },
    child: ApScaffold(
      title: title,
      actions: [
        if (onDelete != null)
          ApIconButton(
            icon: ApIcons.trash2,
            label: trKey('commonDelete'),
            color: context.ap.danger,
            onPressed: busy ? null : onDelete,
          ),
      ],
      bottom: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: ApLayout.form - 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KeepOpen(
                child: ledgerId == null
                    ? const SizedBox.shrink()
                    : OtherLedgerNote(ledgerId!),
              ),
              if (error != null) PlanError(error!),
              ApButton(
                key: const ValueKey('plan-save'),
                label: saveLabel,
                large: true,
                busy: busy,
                onPressed: onSave,
              ),
            ],
          ),
        ),
      ),
      body: AbsorbPointer(
        absorbing: busy,
        child: AnimatedOpacity(
          opacity: busy ? .6 : 1,
          duration: apTime(context, ApTime.toggle),
          child: LayoutBuilder(
            builder: (context, box) {
              final side = ((box.maxWidth - ApLayout.form) / 2).clamp(
                0.0,
                double.infinity,
              );
              return ListView(
                controller: scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(side + 16, 8, side + 16, 24),
                children: [
                  for (final (index, child) in children.indexed) ...[
                    if (index > 0) const SizedBox(height: 16),
                    child,
                  ],
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

/// 沒存成的原因，放在按鈕上面，一直看得到。
class PlanError extends StatelessWidget {
  const PlanError(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(ApIcons.circleAlert, size: 20, color: p.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: ApType.body.copyWith(color: p.danger)),
            ),
          ],
        ),
      ),
    );
  }
}

/// 按下去打開面板的欄位，外觀和 `ApSelect` 相同。
class PlanPick extends StatelessWidget {
  const PlanPick({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.icon = ApIcons.chevronDown,
    this.leading,
    this.helper,
    this.error,
    this.strong = false,
  });

  final String label;

  /// 還沒選時是 null，顯示「請選擇」，金額是「輸入金額」。
  final String? value;
  final VoidCallback? onTap;
  final IconData icon;
  final Widget? leading;
  final String? helper, error;

  /// 金額用比較大的字。
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return ApFieldFrame(
      label: label,
      helper: helper,
      error: error,
      child: Semantics(
        button: true,
        child: Material(
          color: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ApCorner.control),
            side: BorderSide(
              color: error != null
                  ? p.danger
                  : onTap == null
                  ? p.line
                  : p.lineStrong,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: ApLayout.touch),
              // 左邊和文字欄位的字對齊；金額的字比較大，上下留少一點才一樣高。
              padding: EdgeInsetsDirectional.fromSTEB(
                leading == null ? 18 : 12,
                leading == null && !strong ? 12 : 8,
                14,
                leading == null && !strong ? 12 : 8,
              ),
              child: Row(
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 10)],
                  Expanded(
                    child: Text(
                      value ??
                          trKey(
                            strong ? 'uiAppPlanEnterAmount' : 'uiAppChoose',
                          ),
                      style:
                          (strong && value != null ? ApType.title : ApType.row)
                              .copyWith(
                                color: value == null ? p.text3 : p.text,
                              ),
                    ),
                  ),
                  if (onTap != null) Icon(icon, size: 18, color: p.text2),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
