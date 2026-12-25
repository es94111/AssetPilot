import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'tx_filter.dart';

/// 選月份，回傳換好日期的條件。
Future<TxFilter?> txPickMonth(BuildContext context, TxFilter filter) =>
    apShowSheet<TxFilter>(
      context,
      title: trKey('uiAppTxPickMonth'),
      builder: (context) => _MonthSheet(filter),
    );

class _MonthSheet extends StatefulWidget {
  const _MonthSheet(this.filter);

  final TxFilter filter;

  @override
  State<_MonthSheet> createState() => _MonthSheetState();
}

class _MonthSheetState extends State<_MonthSheet> {
  final _today = txToday();
  late int _year =
      (widget.filter.month ?? widget.filter.from ?? widget.filter.to ?? _today)
          .year;

  void _pick(DateTime? from, DateTime? to) =>
      Navigator.pop(context, widget.filter.withDates(from, to));

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final current = widget.filter.month;
    final large = MediaQuery.textScalerOf(context).scale(16) >= 26;
    final columns = large ? 2 : 3;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            children: [
              ApChip(
                label: trKey('uiAppTxAllTime'),
                selected: !widget.filter.hasDates,
                onTap: () => _pick(null, null),
              ),
              ApChip(
                label: trKey('uiAppTxLast3Months'),
                onTap: () => _pick(
                  DateTime(_today.year, _today.month - 2),
                  DateTime(_today.year, _today.month + 1, 0),
                ),
              ),
              ApChip(
                label: trKey('uiAppTxThisYear'),
                onTap: () =>
                    _pick(DateTime(_today.year), DateTime(_today.year, 12, 31)),
              ),
            ],
          ),
          Row(
            children: [
              ApIconButton(
                icon: ApIcons.chevronLeft,
                label: trKey('uiAppTxPreviousYear'),
                onPressed: () => setState(() => _year--),
              ),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    trKey('uiAppTxYear', {'year': _year}),
                    textAlign: TextAlign.center,
                    style: ApType.section,
                  ),
                ),
              ),
              ApIconButton(
                icon: ApIcons.chevronRight,
                label: trKey('uiAppTxNextYear'),
                onPressed: () => setState(() => _year++),
              ),
            ],
          ),
          for (var first = 1; first <= 12; first += columns)
            Row(
              children: [
                for (var month = first; month < first + columns; month++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: _MonthCell(
                        label: trKey('uiAppTxMonth', {'month': month}),
                        selected:
                            current?.year == _year && current?.month == month,
                        now: _today.year == _year && _today.month == month,
                        onTap: () => _pick(
                          DateTime(_year, month),
                          DateTime(_year, month + 1, 0),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 4),
          Text(
            trKey('uiAppTxCustomDateHint'),
            style: ApType.sub.copyWith(color: p.text3),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _MonthCell extends StatelessWidget {
  const _MonthCell({
    required this.label,
    required this.selected,
    required this.now,
    required this.onTap,
  });

  final String label;
  final bool selected;

  /// 這個月，用外框標出來。
  final bool now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      child: Material(
        color: selected ? p.accentSoft : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ApCorner.control),
          side: now && !selected
              ? BorderSide(color: p.lineStrong)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: ApLayout.touch),
            alignment: Alignment.center,
            child: Text(
              label,
              style: ApType.row.copyWith(
                color: selected ? p.accentText : p.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
