import 'package:material_ui/material_ui.dart';

import '../plan/plan_widgets.dart' show PlanColumn, planTwoColumns;
import '../settings/settings_parts.dart' show bigText;
import 'backup/database_card.dart';
import 'backup/mega_card.dart';
import 'backup/restic_card.dart';

/// 整站備份與還原、Restic、MEGA S4。放在「匯入匯出」最下面。
/// [canChange] 是超級管理員；一般管理員只看得到 MEGA S4 的狀態，和網頁相同。
class SiteBackup extends StatelessWidget {
  const SiteBackup({super.key, required this.canChange});

  final bool canChange;

  @override
  Widget build(BuildContext context) {
    if (!canChange) return const MegaCard(canChange: false);
    return LayoutBuilder(
      builder: (context, box) =>
          box.maxWidth >= planTwoColumns && !bigText(context)
          ? const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: PlanColumn([
                    DatabaseCard(),
                    MegaCard(canChange: true),
                  ]),
                ),
                SizedBox(width: 16),
                Expanded(child: ResticCard()),
              ],
            )
          : const PlanColumn([
              DatabaseCard(),
              ResticCard(),
              MegaCard(canChange: true),
            ]),
    );
  }
}
