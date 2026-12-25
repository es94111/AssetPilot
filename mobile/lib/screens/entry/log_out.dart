import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../offline/draft_groups.dart';
import '../../offline/offline_draft_service.dart';
import '../../ui/ui.dart';

/// 先問一次再登出。還有沒送出的草稿時說清楚有幾筆、會怎樣：
/// 草稿留在這台裝置，同一個帳號登入後找得回來，不會自動入帳。
/// 按下確認後先呼叫 [onStart]，網路慢時才看得出正在登出。
Future<void> confirmLogOut(
  BuildContext context, {
  required VoidCallback onStart,
  required VoidCallback onLoggedOut,
}) async {
  final drafts = await OfflineDraftService.instance.groups();
  if (!context.mounted) return;
  // 其他帳本的也算，登出後一樣看不到。
  final waiting = drafts.fold(0, (sum, group) => sum + group.outstanding);
  final sure = await apConfirm(
    context,
    title: trKey(
      waiting > 0 ? 'offlineDraftsLogoutWarningTitle' : 'uiAppMoreLogoutTitle',
    ),
    message: waiting > 0
        ? trKey('offlineDraftsLogoutWarningHint', {'count': waiting})
        : trKey('uiAppMoreLogoutHint'),
    confirmLabel: trKey('shellLogout'),
  );
  if (!sure || !context.mounted) return;
  onStart();
  await ApiClient.instance.logout();
  if (!context.mounted) return;
  Navigator.of(context).popUntil((route) => route.isFirst);
  onLoggedOut();
}
