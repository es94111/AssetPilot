import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_pages.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanForm, planTwoColumns;
import '../settings/settings_parts.dart';
import '../stocks/section_slivers.dart' show CardListSliver;

/// 紀錄的頁面：很長的清單只建立看得到的列。平板把 [side] 放在右邊那一欄，
/// 手機接在清單後面。
class RecordsPage extends StatelessWidget {
  const RecordsPage({
    super.key,
    required this.title,
    required this.about,
    this.canWrite = true,
    required this.onRefresh,
    this.dirty = false,
    this.busy = false,
    this.onBack,
    required this.top,
    required this.count,
    required this.row,
    this.dim = false,
    this.bottom = const [],
    required this.side,
    this.bar,
  });

  final String title, about;
  final bool canWrite, dirty, busy;
  final Future<void> Function() onRefresh;

  /// 有值時，返回先做這件事，例如離開選取。
  final VoidCallback? onBack;

  /// 清單上面的內容，[wide] 是分成兩欄時。
  final List<Widget> Function(bool wide) top;
  final int count;
  final Widget Function(int index) row;

  /// 正在換成別的內容，先把舊的變淡而且不能按。
  final bool dim;
  final List<Widget> bottom;
  final List<Widget> Function(bool wide) side;

  /// 固定在下面的動作。
  final Widget? bar;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !dirty && !busy && onBack == null,
    onPopInvokedWithResult: (popped, _) async {
      if (popped || busy) return;
      if (onBack != null) return onBack!();
      if (await PlanForm.leave(context) && context.mounted) {
        Navigator.of(context).pop();
      }
    },
    child: KeepOpen(
      child: ApScaffold(title: title, bottom: bar, body: _body()),
    ),
  );

  Widget _body() => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= planTwoColumns && !bigText(context);
      final width = wide ? ApLayout.content : ApLayout.form;
      final margin = ((box.maxWidth - width) / 2).clamp(0.0, double.infinity);
      final end = ApScaffold.bottomPadding(context);
      Widget item(Widget child) => SliverPadding(
        // 前面的東西變多變少時，有名字的那一塊才不會重建。
        key: child.key == null ? null : ValueKey((child.key,)),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        sliver: SliverToBoxAdapter(child: child),
      );
      final list = ApRefresh(
        onRefresh: onRefresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            item(
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  about,
                  style: ApType.body.copyWith(color: context.ap.text2),
                ),
              ),
            ),
            if (!canWrite)
              item(
                SettingNotice(
                  trKey('uiAdminReadOnlyHere'),
                  kind: NoticeKind.info,
                ),
              ),
            for (final child in top(wide)) item(child),
            if (count > 0) ...[
              SliverIgnorePointer(
                ignoring: dim,
                sliver: SliverOpacity(
                  opacity: dim ? .5 : 1,
                  sliver: CardListSliver(count: count, row: row),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 12)),
            ],
            for (final child in bottom) item(child),
            if (!wide)
              for (final child in side(false)) item(child),
            SliverToBoxAdapter(child: SizedBox(height: end - 12)),
          ],
        ),
      );
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: margin),
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 3, child: list),
                  Expanded(
                    flex: 2,
                    child: ListView.separated(
                      primary: false,
                      padding: EdgeInsets.fromLTRB(0, 8, 16, end),
                      itemCount: side(true).length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (_, index) => side(true)[index],
                    ),
                  ),
                ],
              )
            : list,
      );
    },
  );
}

/// 紀錄的一列：主行、右邊的時間、第二行的說明。[alert] 是要特別注意的字。
class RecordRow extends StatelessWidget {
  const RecordRow({
    super.key,
    required this.title,
    required this.time,
    required this.detail,
    this.alert = '',
    this.danger = true,
    required this.onTap,
    this.onLongPress,
    this.picked,
  });

  final String title, time, detail, alert;

  /// [alert] 用紅色，否則只是粗體。
  final bool danger;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// 正在選取時，這一筆有沒有選。不能選或沒有在選取時是 null。
  final bool? picked;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final picked = this.picked;
    final stacked = bigText(context);
    final aside = Text(time, style: ApType.sub.copyWith(color: p.text2));
    return MergeSemantics(
      child: Semantics(
        button: true,
        checked: picked,
        child: Material(
          color: picked == true
              ? p.accentSoft
              : p.accentSoft.withValues(alpha: 0),
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: ApLayout.rowPhone),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    if (picked != null) ...[
                      _Tick(picked),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Expanded(child: Text(title, style: ApType.row)),
                              if (!stacked) ...[
                                const SizedBox(width: 12),
                                aside,
                              ],
                            ],
                          ),
                          Text.rich(
                            TextSpan(
                              children: [
                                if (alert.isNotEmpty)
                                  TextSpan(
                                    text: detail.isEmpty ? alert : '$alert・',
                                    style: TextStyle(
                                      color: danger ? p.danger : p.text,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                TextSpan(text: detail),
                              ],
                            ),
                            style: ApType.sub.copyWith(color: p.text2),
                          ),
                          if (stacked) aside,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick(this.on);

  final bool on;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? p.accent : null,
        border: on ? null : Border.all(color: p.lineStrong, width: 1.5),
      ),
      child: on ? Icon(ApIcons.check, size: 16, color: p.onAccent) : null,
    );
  }
}
