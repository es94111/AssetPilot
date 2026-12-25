import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'plan_save.dart';

/// 表單存檔：鎖住畫面、記住打開時的帳本、失敗時把原因留在按鈕上面。
/// [T] 是要存的那一種資料。
mixin PlanSaving<W extends StatefulWidget, T> on State<W> {
  final ledger = PlanLedger();
  bool busy = false;
  String? error;

  /// 別的裝置剛存的內容。看過以後再按一次，就照這裡的存。
  T? theirs;

  String saveLabel(bool isNew) => trKey(
    theirs != null
        ? 'uiAppPlanSaveMine'
        : error != null
        ? 'uiAppRetry'
        : isNew
        ? 'uiAddSave'
        : 'uiAddSaveEdit',
  );

  /// 存好就關閉，把 [done] 交給上一頁顯示。
  Future<void> submit(
    Future<PlanSaved> Function() save, {
    required String Function() done,
  }) async {
    if (busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    String? problem;
    try {
      switch (await ledger.run(save)) {
        case PlanSaved.saved:
          if (!mounted) return;
          apHaptic(ApHaptic.saved);
          return Navigator.pop(context, done());
        case PlanSaved.conflict:
          problem = trKey('uiAppPlanConflictForm');
        case PlanSaved.gone:
          problem = trKey('uiAppPlanGone');
      }
    } catch (e) {
      problem = planSaveError(e);
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      error = problem;
    });
  }

  /// 有欄位沒填好時，捲到那一格。
  void reveal(GlobalKey key) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final field = key.currentContext;
        if (field != null && field.mounted) {
          Scrollable.ensureVisible(
            field,
            alignment: .2,
            duration: MediaQuery.disableAnimationsOf(field)
                ? Duration.zero
                : ApTime.expand,
          );
        }
      });
}

/// 一個欄位兩邊的內容。
typedef PlanDifference = ({String label, String theirs, String mine});

/// 別的裝置剛改過同一筆：兩邊的內容並排，讓使用者選。
class PlanConflict extends StatelessWidget {
  const PlanConflict({
    super.key,
    required this.differences,
    required this.onTheirs,
  });

  final List<PlanDifference> differences;
  final VoidCallback onTheirs;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    Widget cell(String label, String text) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: ApType.sub.copyWith(color: p.text2)),
          Text(text, style: ApType.row.copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(trKey('uiAppPlanConflictTitle'), style: ApType.section),
          ),
          for (final item in differences) ...[
            const SizedBox(height: 12),
            Text(item.label, style: ApType.body.copyWith(color: p.text2)),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cell(trKey('uiAppPlanTheirs'), item.theirs),
                const SizedBox(width: 12),
                cell(trKey('uiAppPlanMine'), item.mine),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ApButton.outline(
              label: trKey('uiAppPlanUseTheirs'),
              onPressed: onTheirs,
            ),
          ),
        ],
      ),
    );
  }
}

/// 兩個短欄位並排，螢幕窄或字放大時上下排。
class PlanPair extends StatelessWidget {
  const PlanPair(this.first, this.second, {super.key});

  final Widget first, second;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(16) >= 22) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [first, const SizedBox(height: 16), second],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 3, child: first),
        const SizedBox(width: 12),
        Expanded(flex: 2, child: second),
      ],
    );
  }
}

/// 進度條：已經完成多少。和花費的長條不同，越滿越好，所以不會變色。
class PlanProgress extends StatelessWidget {
  const PlanProgress({super.key, required this.value, this.height = 10});

  final double value;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(ApCorner.pill),
      child: LinearProgressIndicator(
        value: value.isFinite ? value.clamp(0, 1) : 0,
        minHeight: height,
        color: context.ap.text,
        backgroundColor: context.ap.surface2,
      ),
    ),
  );
}

/// 琥珀色圖示加一句話，提醒需要看一下的事。不用紅色，也不責備。
class PlanNotice extends StatelessWidget {
  const PlanNotice(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(ApIcons.circleAlert, size: 18, color: context.ap.warn),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(text, style: ApType.body.copyWith(color: context.ap.warn)),
      ),
    ],
  );
}
