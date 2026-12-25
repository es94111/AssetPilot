import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import 'goals_source.dart';
import 'plan_save.dart';
import 'plan_widgets.dart';

/// 目標與貸款的詳細頁共同的外框：標題、編輯、刪除，內容跟著 [source] 更新。
/// 那一筆在別處刪掉，或換了帳本時自動回上一頁。
class PlanDetail<T> extends StatefulWidget {
  const PlanDetail({
    super.key,
    required this.source,
    required this.find,
    required this.name,
    required this.form,
    required this.deleteTitle,
    required this.deleteBody,
    required this.onDelete,
    required this.slivers,
  });

  final GoalsSource source;
  final T? Function(GoalsBook book) find;
  final String Function(T item) name;
  final Widget Function(GoalsBook book, T item) form;
  final String Function(T item) deleteTitle;
  final String deleteBody;
  final Future<void> Function(T item) onDelete;
  final List<Widget> Function(BuildContext context, GoalsBook book, T item)
  slivers;

  @override
  State<PlanDetail<T>> createState() => _PlanDetailState<T>();
}

class _PlanDetailState<T> extends State<PlanDetail<T>> {
  bool _busy = false;
  bool _leaving = false;

  /// 這一頁屬於打開時的帳本。
  late final _ledger = PlanLedger();

  Future<void> _edit(GoalsBook book, T item) async {
    final message = await Navigator.of(context, rootNavigator: true)
        .push<String>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => widget.form(book, item),
          ),
        );
    if (message == null || !mounted) return;
    apToast(context, message);
    await widget.source.load();
  }

  Future<void> _delete(T item) async {
    final name = widget.name(item);
    final sure = await apConfirm(
      context,
      title: widget.deleteTitle(item),
      message: widget.deleteBody,
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!sure || !mounted) return;
    setState(() => _busy = true);
    try {
      await _ledger.run(() => widget.onDelete(item));
      if (!mounted) return;
      _leaving = true;
      return Navigator.pop(context, trKey('uiAppPlanDeleted', {'name': name}));
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      apToast(context, planSaveError(error), kind: ApToastKind.error);
      await widget.source.load();
    }
  }

  void _leave() {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      // 上面還有編輯表單時不關，讓使用者自己決定怎麼處理填好的內容。
      if (route == null || !route.isCurrent) {
        _leaving = false;
        return;
      }
      Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.source,
      ApiClient.instance.activeLedgerReadOnlyChanges,
    ]),
    builder: (context, _) {
      final book = widget.source.data;
      final item = book == null || _ledger.id != _ledger.api.activeLedgerId
          ? null
          : widget.find(book);
      if (book == null || item == null) {
        _leave();
        return const ApScaffold(body: SizedBox.shrink());
      }
      final readOnly = ApiClient.instance.activeLedgerReadOnly;
      return ApScaffold(
        title: widget.name(item),
        actions: [
          const ApHideAmountsButton(),
          if (!readOnly) ...[
            ApIconButton(
              icon: ApIcons.pencil,
              label: trKey('commonEdit'),
              onPressed: _busy ? null : () => _edit(book, item),
            ),
            ApIconButton(
              icon: ApIcons.trash2,
              label: trKey('commonDelete'),
              color: context.ap.danger,
              onPressed: _busy ? null : () => _delete(item),
            ),
          ],
        ],
        body: LayoutBuilder(
          builder: (context, box) {
            final side = ((box.maxWidth - ApLayout.form) / 2).clamp(
              0.0,
              double.infinity,
            );
            return ApRefresh(
              onRefresh: widget.source.load,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (widget.source.error != null)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side + 16, 12, side + 16, 0),
                      sliver: SliverToBoxAdapter(
                        child: PlanStale(
                          error: widget.source.error,
                          at: widget.source.savedAt,
                          onRetry: widget.source.loading
                              ? null
                              : widget.source.load,
                        ),
                      ),
                    ),
                  for (final sliver in widget.slivers(context, book, item))
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side + 16, 12, side + 16, 0),
                      sliver: sliver,
                    ),
                  SliverToBoxAdapter(
                    child: SizedBox(height: ApScaffold.bottomPadding(context)),
                  ),
                ],
              ),
            );
          },
        ),
      );
    },
  );
}

/// 試算用的加減按鈕，中間的金額也可以直接輸入。
class PlanStepper extends StatelessWidget {
  const PlanStepper({
    super.key,
    required this.value,
    required this.step,
    required this.least,
    required this.onChanged,
    required this.onType,
  });

  final num value, step, least;
  final ValueChanged<num> onChanged;
  final VoidCallback onType;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ApIconButton(
        icon: ApIcons.minus,
        label: trKey('uiAppPlanLess', {'amount': formatMoney(step)}),
        onPressed: value - step < least ? null : () => onChanged(value - step),
      ),
      Expanded(
        child: Semantics(
          button: true,
          liveRegion: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(ApCorner.control),
            onTap: onType,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: ApLayout.touch),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ApMoney(value, symbol: true, style: ApType.amountMid),
                ),
              ),
            ),
          ),
        ),
      ),
      ApIconButton(
        icon: ApIcons.plus,
        label: trKey('uiAppPlanMore', {'amount': formatMoney(step)}),
        onPressed: () => onChanged(value + step),
      ),
    ],
  );
}
