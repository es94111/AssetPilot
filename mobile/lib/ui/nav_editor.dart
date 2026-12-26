import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../home_preferences.dart';
import '../l10n.dart';
import '../ledger_pages.dart';
import 'controls.dart';
import 'icons.dart';
import 'nav_bar.dart';
import 'palette.dart';
import 'sheet.dart';

/// 所有能放進導覽的目的地。平板側欄全部列出，手機從中選兩個。
ApDestination apDestination(String id) => switch (id) {
  'home' => ApDestination(
    id: id,
    label: trKey('mobileLegacyHome'),
    icon: ApIcons.house,
    selectedIcon: ApIconsBold.house,
  ),
  'transactions' => ApDestination(
    id: id,
    label: trKey('mobileLegacyTransactions'),
    icon: ApIcons.receiptText,
    selectedIcon: ApIconsBold.receiptText,
  ),
  'accounts' => ApDestination(
    id: id,
    label: trKey('featuresCommonAccount'),
    icon: ApIcons.wallet,
    selectedIcon: ApIconsBold.wallet,
  ),
  'stocks' => ApDestination(
    id: id,
    label: trKey('uiAppInvest'),
    icon: ApIcons.chartLine,
    selectedIcon: ApIconsBold.chartLine,
  ),
  'budget' => ApDestination(
    id: id,
    label: trKey('mobileLegacyBudgets'),
    icon: ApIcons.gauge,
    selectedIcon: ApIconsBold.gauge,
  ),
  'reports' => ApDestination(
    id: id,
    label: trKey('uiAppReports'),
    icon: ApIcons.chartColumn,
    selectedIcon: ApIconsBold.chartColumn,
  ),
  _ => ApDestination(
    id: 'more',
    label: trKey('mobileLegacyMore'),
    icon: ApIcons.ellipsis,
    selectedIcon: ApIconsBold.ellipsis,
  ),
};

/// 選底部的兩格，取消時回傳 null。
Future<MobileNavigationPreference?> apEditNavigation(
  BuildContext context,
  MobileNavigationPreference current,
) => showModalBottomSheet<MobileNavigationPreference>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: false,
  builder: (_) => KeepOpen(child: _NavEditor(current)),
);

class _NavEditor extends StatefulWidget {
  const _NavEditor(this.initial);

  final MobileNavigationPreference initial;

  @override
  State<_NavEditor> createState() => _NavEditorState();
}

class _NavEditorState extends State<_NavEditor> {
  late List<String> _picked = [...widget.initial.destinationIds];

  void _toggle(String id) => setState(() {
    if (_picked.contains(id)) {
      _picked = [..._picked]..remove(id);
    } else {
      // 已經選滿時換掉右邊那一格，不用先取消別的。
      _picked = [..._picked.take(mobileNavigationSlots - 1), id];
    }
  });

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final full = _picked.length == mobileNavigationSlots;
    return ApSheet(
      title: trKey('uiAppEditNavTitle'),
      doneLabel: trKey('commonSave'),
      onDone: full
          ? () => Navigator.pop(
              context,
              MobileNavigationPreference.fromIds(_picked),
            )
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              trKey('uiAppEditNavHint'),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ),
          for (final id in mobileNavigationIds)
            _option(context, apDestination(id), _picked.indexOf(id)),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ApButton.text(
                icon: ApIcons.arrowLeftRight,
                label: trKey('uiAppNavSwap'),
                onPressed: full
                    ? () => setState(() => _picked = [..._picked.reversed])
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _option(BuildContext context, ApDestination item, int slot) {
    final p = context.ap;
    final selected = slot >= 0;
    return MergeSemantics(
      child: Semantics(
        button: true,
        checked: selected,
        child: InkWell(
          onTap: () => _toggle(item.id),
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(
                  selected ? item.selectedIcon : item.icon,
                  color: selected ? p.accentText : p.text2,
                ),
                const SizedBox(width: 16),
                Expanded(child: Text(item.label, style: ApType.row)),
                if (selected) ...[
                  Text(
                    trKey(slot == 0 ? 'uiAppNavLeft' : 'uiAppNavRight'),
                    style: ApType.sub.copyWith(color: p.accentText),
                  ),
                  const SizedBox(width: 8),
                  Icon(ApIcons.check, size: 20, color: p.accentText),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
