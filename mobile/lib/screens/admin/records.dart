import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ledger_pages.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanForm, planTwoColumns;
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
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

typedef FilterFields<F> = List<Widget> Function(
  F value,
  ValueChanged<F> onChanged,
);

/// 篩選：手機是一顆按鈕，從底部打開；平板直接排在右邊，見 [FilterCard]。
class FilterButton<F> extends StatelessWidget {
  const FilterButton({
    super.key,
    required this.value,
    required this.none,
    required this.countOf,
    required this.fields,
    required this.onChanged,
  });

  final F value, none;

  /// 用了幾個條件。
  final int Function(F value) countOf;
  final FilterFields<F> fields;
  final ValueChanged<F> onChanged;

  @override
  Widget build(BuildContext context) {
    final count = countOf(value);
    return ApButton.outline(
      icon: ApIcons.slidersHorizontal,
      label: count == 0
          ? trKey('uiAdminRecordsFilters')
          : trKey('uiAdminRecordsFiltersOn', {'count': count}),
      onPressed: () async {
        final next = await showModalBottomSheet<F>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: false,
          builder: (_) => _FilterSheet(this),
        );
        if (next != null) onChanged(next);
      },
    );
  }
}

class _FilterSheet<F> extends StatefulWidget {
  const _FilterSheet(this.from);

  final FilterButton<F> from;

  @override
  State<_FilterSheet<F>> createState() => _FilterSheetState<F>();
}

class _FilterSheetState<F> extends State<_FilterSheet<F>> {
  late F _value = widget.from.value;

  @override
  Widget build(BuildContext context) => ApSheet(
    title: trKey('uiAdminRecordsFilters'),
    doneLabel: trKey('uiAdminRecordsSee'),
    onDone: () => Navigator.pop(context, _value),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          ...widget.from.fields(
            _value,
            (next) => setState(() => _value = next),
          ),
          if (widget.from.countOf(_value) > 0)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ApButton.text(
                label: trKey('uiAdminRecordsClear'),
                onPressed: () => setState(() => _value = widget.from.none),
              ),
            ),
        ],
      ),
    ),
  );
}

/// 平板右邊那一欄的篩選，改了馬上生效。
class FilterCard extends StatelessWidget {
  const FilterCard({super.key, required this.fields});

  final List<Widget> fields;

  @override
  Widget build(BuildContext context) => ApCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Semantics(
          header: true,
          child: Text(trKey('uiAdminRecordsFilters'), style: ApType.section),
        ),
        ...fields,
      ],
    ),
  );
}

/// 從哪一天、到哪一天。兩個互相限制，不會選出沒有結果的期間。
List<Widget> dateFields(
  DateTime? from,
  DateTime? to,
  void Function(DateTime? from, DateTime? to) onChanged,
) => [
  _DateField(
    label: trKey('uiAdminRecordsFrom'),
    value: from,
    last: to,
    onChanged: (day) => onChanged(day, to),
  ),
  _DateField(
    label: trKey('uiAdminRecordsTo'),
    value: to,
    first: from,
    onChanged: (day) => onChanged(from, day),
  ),
];

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    this.first,
    this.last,
    required this.onChanged,
  });

  final String label;
  final DateTime? value, first, last;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final value = this.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              label,
              style: ApType.body.copyWith(
                fontSize: 14,
                height: 20 / 14,
                fontWeight: FontWeight.w500,
                color: p.text2,
              ),
            ),
          ),
        ),
        Material(
          color: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ApCorner.control),
            side: BorderSide(color: p.lineStrong),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Expanded(
                child: MergeSemantics(
                  child: Semantics(
                    button: true,
                    label: label,
                    child: InkWell(
                      onTap: () async {
                        final day = await apPickDate(
                          context,
                          initial:
                              value ?? last ?? first ?? LedgerClock.today(),
                          first: first,
                          last: last,
                          today: LedgerClock.today(),
                        );
                        if (day != null) onChanged(day);
                      },
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: ApLayout.touch,
                        ),
                        alignment: AlignmentDirectional.centerStart,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Text(
                          value == null
                              ? trKey('uiAppChoose')
                              : dateWords(value),
                          style: ApType.row.copyWith(
                            color: value == null ? p.text3 : p.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (value != null)
                // 清除和選日期是兩顆按鈕，分開報讀。
                ApIconButton(
                  icon: ApIcons.x,
                  label: '${trKey('commonClear')}：$label',
                  color: p.text2,
                  onPressed: () => onChanged(null),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 符合條件的有幾筆，用了條件時可以一次清掉。
class FoundLine extends StatelessWidget {
  const FoundLine({super.key, required this.text, required this.onClear});

  final String text;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: ApLayout.touch),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      heightFactor: 1,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Semantics(
              liveRegion: true,
              child: Text(
                text,
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
            ),
          ),
          if (onClear != null)
            ApButton.text(
              label: trKey('uiAdminRecordsClear'),
              onPressed: onClear,
            ),
        ],
      ),
    ),
  );
}
