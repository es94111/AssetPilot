import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart';
import 'invest_text.dart';

/// 頁面標題。唯讀帳本時旁邊寫一個小標。
class InvestTitle extends StatelessWidget {
  const InvestTitle({super.key, required this.readOnly});

  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final pushed = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    return LedgerTitle(
      // 從別頁打開的，換帳本要先回到分頁。
      canSwitch: !pushed,
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            header: true,
            namesRoute: true,
            child: Text(
              trKey('uiAppInvest'),
              style: pushed ? ApType.section : ApType.title,
            ),
          ),
          if (readOnly)
            Semantics(
              label: trKey('ledgerReadOnlyNotice'),
              excludeSemantics: true,
              child: SmallTag(investText('ReadOnly')),
            ),
        ],
      ),
    );
  }
}
