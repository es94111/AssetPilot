import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../home_preferences.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';

/// 模組的名稱，和首頁卡片的標題相同。
String homeModuleName(String id) => switch (id) {
  'recent' => trKey('uiAppHomeRecent'),
  'spending' => trKey('uiAppHomeSpending'),
  'netWorth' => trKey('uiAppHomeNetWorth'),
  'upcoming' => trKey('uiAppHomeUpcoming', {'days': 7}),
  'heatmap' => trKey('uiAppHomeHeatmap'),
  'invest' => trKey('uiAppInvest'),
  _ => trKey('uiAppHomeGoals'),
};

/// 編輯首頁：開關、排序、預覽。按「儲存」才會套用，回傳新的版面。
class HomeEditor extends StatefulWidget {
  const HomeEditor({
    super.key,
    required this.initial,
    this.suggestInvest = false,
  });

  final HomeLayoutPreference initial;

  /// 這個人有持股。投資還關著時，說打開會看到什麼。
  final bool suggestInvest;

  @override
  State<HomeEditor> createState() => _HomeEditorState();
}

class _HomeEditorState extends State<HomeEditor> {
  late HomeLayoutPreference _layout = widget.initial;

  void _move(int from, int to) {
    if (to < 0 || to >= _layout.order.length) return;
    final order = [..._layout.order];
    order.insert(to, order.removeAt(from));
    setState(
      () =>
          _layout = HomeLayoutPreference(order: order, hidden: _layout.hidden),
    );
  }

  void _show(String id, bool visible) => setState(
    () => _layout = HomeLayoutPreference(
      order: _layout.order,
      hidden: visible
          ? _layout.hidden.difference({id})
          : {..._layout.hidden, id},
    ),
  );

  Future<void> _leave() async {
    final leave =
        _layout == widget.initial ||
        await apConfirm(
          context,
          title: trKey('uiAddDiscardTitle'),
          confirmLabel: trKey('uiAddDiscard'),
          cancelLabel: trKey('uiAddKeepEditing'),
        );
    if (leave && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _layout == widget.initial,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(_leave());
    },
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final p = context.ap;
    final defaults = HomeLayoutPreference.defaults();
    final order = _layout.order;
    final wide = MediaQuery.sizeOf(context).width >= ApLayout.tablet;
    return ApScaffold(
      title: trKey('uiAppHomeEdit'),
      actions: [
        ApButton.text(
          label: trKey('uiAppHomeEditReset'),
          onPressed: _layout == defaults
              ? null
              : () => setState(() => _layout = defaults),
        ),
      ],
      bottom: ApButton(
        label: trKey('commonSave'),
        large: true,
        onPressed: _layout == widget.initial
            ? null
            : () => Navigator.pop(context, _layout),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: wide ? ApLayout.form : double.infinity,
          ),
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            buildDefaultDragHandles: false,
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: _Preview(layout: _layout)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final (name, layout) in [
                      (trKey('uiHomePresetDaily'), HomeLayoutPreference.daily),
                      (
                        trKey('uiHomePresetAssets'),
                        HomeLayoutPreference.assets,
                      ),
                      (
                        trKey('uiHomePresetSimple'),
                        HomeLayoutPreference.simple,
                      ),
                    ])
                      ApChip(
                        label: name,
                        selected: _layout.looksLike(layout),
                        onTap: () => setState(() => _layout = layout),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                  child: Text(
                    trKey('uiAppHomeEditHint'),
                    style: ApType.body.copyWith(color: p.text2),
                  ),
                ),
              ],
            ),
            proxyDecorator: (child, _, _) => DecoratedBox(
              decoration: BoxDecoration(
                color: p.raised,
                borderRadius: BorderRadius.circular(ApCorner.control),
                boxShadow: ApShadow.float,
              ),
              child: child,
            ),
            itemCount: order.length,
            onReorderItem: _move,
            itemBuilder: (context, index) => _EditRow(
              key: ValueKey(order[index]),
              index: index,
              last: index == order.length - 1,
              name: homeModuleName(order[index]),
              visible: _layout.isVisible(order[index]),
              hint:
                  widget.suggestInvest &&
                      order[index] == 'invest' &&
                      !_layout.isVisible('invest')
                  ? trKey('uiHomeEditSuggestInvest')
                  : null,
              onMove: (to) => _move(index, to),
              onShow: (value) => _show(order[index], value),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditRow extends StatelessWidget {
  const _EditRow({
    super.key,
    required this.index,
    required this.last,
    required this.name,
    required this.visible,
    this.hint,
    required this.onMove,
    required this.onShow,
  });

  final int index;
  final bool last, visible;
  final String name;

  /// 寫在名稱下面的一句話。
  final String? hint;
  final ValueChanged<int> onMove;
  final ValueChanged<bool> onShow;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final title = Text(
      name,
      style: ApType.row.copyWith(color: visible ? p.text : p.text3),
    );
    final note = hint == null
        ? null
        : Text(hint!, style: ApType.sub.copyWith(color: p.text2));
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ApIconButton(
          icon: ApIcons.arrowUpToLine,
          label: trKey('uiHomeEditTop', {'name': name}),
          onPressed: index == 0 ? null : () => onMove(0),
        ),
        ApIconButton(
          icon: ApIcons.chevronUp,
          label: trKey('uiAppHomeEditUp', {'name': name}),
          onPressed: index == 0 ? null : () => onMove(index - 1),
        ),
        ApIconButton(
          icon: ApIcons.chevronDown,
          label: trKey('uiAppHomeEditDown', {'name': name}),
          onPressed: last ? null : () => onMove(index + 1),
        ),
        ApSwitch(
          value: visible,
          label: trKey('uiAppHomeEditShow', {'name': name}),
          onChanged: onShow,
        ),
      ],
    );
    return Material(
      type: MaterialType.transparency,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: p.line)),
        ),
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: index,
              child: Semantics(
                label: trKey('uiAppHomeEditDrag', {'name': name}),
                child: SizedBox.square(
                  dimension: ApLayout.touch,
                  child: Icon(ApIcons.gripVertical, size: 20, color: p.text3),
                ),
              ),
            ),
            Expanded(
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        title,
                        ?note,
                        buttons,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [title, ?note],
                    ),
            ),
            if (!stacked) buttons,
          ],
        ),
      ),
    );
  }
}

/// 縮小的首頁：看得出順序與開了哪些。
class _Preview extends StatelessWidget {
  const _Preview({required this.layout});

  final HomeLayoutPreference layout;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final sky = apSkyFor(12, dark ? Brightness.dark : Brightness.light);
    Widget block(String name) => Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 5),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(ApCorner.tag),
        border: Border.all(color: p.line),
      ),
      child: Text(name, style: ApType.tiny.copyWith(color: p.text2)),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: 190,
        child: DecoratedBox(
          // 邊線要蓋在天空上面。
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ApCorner.card),
            border: Border.all(color: p.lineStrong),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(ApCorner.card),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [sky.colors.first, p.bg],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trKey('uiRouteMonthLeft', {
                          'month': LedgerClock.today().month,
                        }),
                        style: ApType.tiny.copyWith(color: sky.text),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: 5,
                        decoration: BoxDecoration(
                          color: sky.route,
                          borderRadius: BorderRadius.circular(ApCorner.pill),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final id in layout.visible) block(homeModuleName(id)),
                const SizedBox(height: 5),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
