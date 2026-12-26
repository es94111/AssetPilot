import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../settings/settings_words.dart';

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
