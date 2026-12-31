import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanColumn, planTwoColumns;
import 'settings_feed.dart';

export 'settings_notice.dart';

/// 字放得很大時，左右並排的內容改成上下排。
bool bigText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) >= 22;

/// 設定類頁面共同的外框：下拉更新、寬度、平板分兩欄。手機先列 [first] 再列 [second]。
class SettingsBody extends StatelessWidget {
  const SettingsBody({
    super.key,
    this.top,
    required this.first,
    this.second = const [],
    this.onRefresh,
    this.flex = (1, 1),
    this.shown,
    this.controller,
  });

  /// 橫跨兩欄的最上面，和下面的間隔由它自己留，沒有東西時才不會空一段。
  final Widget? top;
  final List<Widget> first, second;
  final Future<void> Function()? onRefresh;

  /// 平板兩欄的寬度比例。
  final (int, int) flex;

  /// 平板右邊那一欄正在看的是哪一個，換了就淡入。
  final Object? shown;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide =
          second.isNotEmpty &&
          box.maxWidth >= planTwoColumns &&
          !bigText(context);
      final width = wide ? ApLayout.content : ApLayout.form;
      final side = ((box.maxWidth - width) / 2).clamp(0.0, double.infinity);
      final children = wide
          ? [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: flex.$1, child: PlanColumn(first)),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: flex.$2,
                    child: ApSwap(id: shown, child: PlanColumn(second)),
                  ),
                ],
              ),
            ]
          : [...first, ...second];
      final list = ListView.separated(
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          side + 16,
          8,
          side + 16,
          ApScaffold.bottomPadding(context),
        ),
        itemCount: children.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, index) => index == 0 && top != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [top!, children[0]],
              )
            : children[index],
      );
      return onRefresh == null
          ? list
          : ApRefresh(onRefresh: onRefresh!, child: list);
    },
  );
}

/// 一組設定：標題、一句說明、幾列、下面的按鈕。
class SettingGroup extends StatelessWidget {
  const SettingGroup({
    super.key,
    required this.title,
    this.hint,
    this.action,
    this.rows = const [],
    this.foot = const [],
    this.dividerInset = 16,
  });

  final String title;
  final String? hint;

  /// 標題右邊的圖示按鈕。
  final Widget? action;
  final List<Widget> rows;
  final List<Widget> foot;
  final double dividerInset;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return ApCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 14, action == null ? 16 : 4, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(title, style: ApType.section),
                      ),
                      if (hint != null)
                        Text(
                          hint!,
                          style: ApType.body.copyWith(color: p.text2),
                        ),
                    ],
                  ),
                ),
                if (action != null)
                  Transform.translate(
                    offset: const Offset(0, -12),
                    child: action,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (final (index, row) in rows.indexed) ...[
            if (index > 0)
              Divider(
                height: 1,
                color: p.line,
                indent: dividerInset,
                endIndent: 16,
              ),
            row,
          ],
          if (foot.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (index, child) in foot.indexed) ...[
                    if (index > 0) const SizedBox(height: 12),
                    child,
                  ],
                ],
              ),
            )
          else
            const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// 一列設定：名稱、一句說明、右邊寫目前的值。可以按時右邊有 ›，
/// 會打開瀏覽器的是向外的箭頭。
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.name,
    this.hint,
    this.value,
    this.valueNote,
    this.warn = false,
    this.accent = false,
    this.leading,
    this.trailing,
    this.onTap,
    this.web = false,
  });

  final String name;
  final String? hint;

  /// 目前的值，還沒讀到時不給。
  final String? value;

  /// 值下面的小字。
  final String? valueNote;

  /// 需要留意的值。
  final bool warn;

  /// 目前選用的那一個。
  final bool accent;
  final Widget? leading;

  /// 右邊的按鈕，和整列分開按。
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool web;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final stacked = bigText(context);
    final now = value == null && valueNote == null
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: stacked
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.end,
            children: [
              if (value != null)
                Text(
                  value!,
                  textAlign: stacked ? TextAlign.start : TextAlign.end,
                  style: ApType.body.copyWith(
                    color: warn
                        ? p.warn
                        : accent
                        ? p.accentText
                        : p.text2,
                    fontWeight: warn || accent ? FontWeight.w600 : null,
                  ),
                ),
              if (valueNote != null)
                Text(
                  valueNote!,
                  textAlign: stacked ? TextAlign.start : TextAlign.end,
                  style: ApType.sub.copyWith(color: p.text2),
                ),
            ],
          );
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: ApType.row),
        if (hint != null)
          Text(hint!, style: ApType.sub.copyWith(color: p.text2)),
        if (stacked && now != null) ...[const SizedBox(height: 2), now],
        if (stacked && trailing != null) ...[
          const SizedBox(height: 4),
          trailing!,
        ],
      ],
    );
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: ApLayout.rowPhone),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(child: words),
              if (!stacked && now != null) ...[
                const SizedBox(width: 12),
                // 很長的值自己換行，不會把名稱擠成直排。
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .45),
                  child: now,
                ),
              ],
              if (!stacked && trailing != null) ...[
                const SizedBox(width: 12),
                trailing!,
              ],
              if (onTap != null && trailing == null) ...[
                const SizedBox(width: 6),
                Icon(
                  web ? ApIcons.externalLink : ApIcons.chevronRight,
                  size: web ? 16 : 18,
                  color: p.text3,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (onTap == null) {
      return trailing == null ? MergeSemantics(child: row) : row;
    }
    final button = Material(
      type: MaterialType.transparency,
      child: Semantics(
        button: !web,
        link: web,
        child: InkWell(onTap: onTap, child: row),
      ),
    );
    // 列裡還有別的按鈕時不能合在一起，不然報讀軟體按不到它。
    return trailing == null
        ? MergeSemantics(child: button)
        : Semantics(container: true, explicitChildNodes: true, child: button);
  }
}

/// 還在讀的列。
class SettingBones extends StatelessWidget {
  const SettingBones({super.key, this.count = 1});

  final int count;

  @override
  Widget build(BuildContext context) => ApSkeleton(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < count; i++)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ApBone(width: 120, height: 16),
                SizedBox(height: 8),
                ApBone(width: 200, height: 12),
              ],
            ),
          ),
      ],
    ),
  );
}

/// 重新讀取這一組的小按鈕。
class ReloadButton extends StatelessWidget {
  const ReloadButton(this.feed, {super.key, required this.title});

  final Feed<Object?> feed;
  final String title;

  @override
  Widget build(BuildContext context) => ApIconButton(
    icon: ApIcons.refreshCw,
    label: '${trKey('uiSettingsReload')}：$title',
    color: context.ap.text2,
    onPressed: feed.loading ? null : feed.load,
  );
}

/// 卡片裡的文字按鈕。按鈕左邊有留白，往左移才和上面的字對齊。
class FootLink extends StatelessWidget {
  const FootLink({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: const Offset(-12, 0),
    child: ApButton.text(label: label, onPressed: onPressed),
  );
}

/// 會怎樣、不會怎樣，一項一行。
class EffectList extends StatelessWidget {
  const EffectList(this.items, {super.key});

  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final style = ApType.body.copyWith(color: context.ap.text2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, item) in items.indexed)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(child: Text('•　', style: style)),
                Expanded(child: Text(item, style: style)),
              ],
            ),
          ),
      ],
    );
  }
}
