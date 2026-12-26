import 'package:material_ui/material_ui.dart';

/// 整站備份與還原、Restic、MEGA S4。放在「匯入匯出」最下面，也是後台「備份」那一區。
/// [canChange] 是超級管理員；一般管理員只看得到 MEGA S4 的狀態，和網頁相同。
class SiteBackup extends StatelessWidget {
  const SiteBackup({super.key, required this.canChange});

  final bool canChange;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
