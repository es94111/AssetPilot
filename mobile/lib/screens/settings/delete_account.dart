import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../offline/offline_draft_store.dart';
import '../../ui/ui.dart';
import '../ledger_screen.dart' show LedgerOption;
import '../transfer/transfer_screen.dart';
import 'confirm_dialog.dart';
import 'settings_parts.dart';

/// 刪除帳號：先說會少掉什麼、請人先備份，輸入信箱以後才送出，伺服器還會再確認
/// 一次身分。成功後清掉這台裝置上的草稿並回到登入頁。
///
/// [ledgers] 裡還有自己擁有的共用帳本時不能刪，要先交給別人或刪掉。
Future<void> deleteMyAccount(
  BuildContext context, {
  required AppUser user,
  required Future<List<LedgerOption>> Function() ledgers,
  required VoidCallback onOpenLedgers,
  required VoidCallback onLoggedOut,
}) async {
  List<LedgerOption> owned;
  try {
    owned = [
      for (final ledger in await ledgers())
        if (ledger.isShared && ledger.role == 'owner') ledger,
    ];
  } catch (_) {
    // 讀不到時照常打開，伺服器會擋下來並說原因。
    owned = const [];
  }
  if (!context.mounted) return;
  if (owned.isNotEmpty) {
    final go = await apConfirm(
      context,
      title: trKey('uiSettingsLeaveDeleteTitle'),
      message: trKey('uiAppSettingsOwns', {
        'names': owned.map((ledger) => ledger.name).join('」「'),
      }),
      confirmLabel: trKey('uiAppSettingsOwnsGo'),
      cancelLabel: trKey('commonClose'),
    );
    if (go) onOpenLedgers();
    return;
  }
  // 刪好以後這一頁馬上會被登入頁換掉，提示要放在最外層。
  final root = Navigator.of(context, rootNavigator: true).context;
  var deleted = false;
  await askAndRun(
    context,
    Confirmation(
      title: trKey('uiSettingsLeaveDeleteTitle'),
      name: trKey('uiSettingsLeaveDeleteBody'),
      effects: [
        trKey('uiSettingsLeaveEffectBooks'),
        trKey('uiSettingsLeaveEffectShared'),
        trKey('uiSettingsLeaveEffectTools'),
      ],
      extra: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ApButton.outline(
          label: trKey('uiSettingsLeaveBackup'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const TransferScreen()),
          ),
        ),
      ),
      word: user.email,
      wordLabel: trKey('uiSettingsLeaveConfirm', {'email': user.email}),
      wordHint: trKey('uiSettingsLeaveConfirmHint'),
      keyboard: TextInputType.emailAddress,
      action: trKey('uiSettingsLeaveForever'),
      run: () async {
        await ApiClient.instance.deleteMyAccount(confirmEmail: user.email);
        deleted = true;
        try {
          await OfflineDraftStore.clearUser(user.id);
        } catch (_) {
          // 帳號已經刪掉了，草稿清不掉也不能說成沒有刪除。
        }
      },
      unsure: trKey('uiAppSettingsDeleteUnsure'),
    ),
  );
  if (!deleted) return;
  if (root.mounted) apToast(root, trKey('mobileLegacyAccountDeleted'));
  if (!context.mounted) return;
  Navigator.of(context).popUntil((route) => route.isFirst);
  onLoggedOut();
}

/// 登出與刪除，放在最下面獨立一區。
class LeaveGroup extends StatelessWidget {
  const LeaveGroup({
    super.key,
    required this.risky,
    required this.leaving,
    required this.onLogOut,
    required this.onDelete,
  });

  /// 沒有任何登入方式，登出後就進不來。
  final bool risky;
  final bool leaving;
  final VoidCallback onLogOut;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final quiet = ApType.body.copyWith(color: context.ap.text2);
    return SettingGroup(
      title: trKey('uiSettingsLeaveTitle'),
      foot: [
        if (risky) SettingNotice(trKey('uiSettingsLeaveSignOutRisk')),
        Text(trKey('uiSettingsLeaveSignOutHint'), style: quiet),
        ApButton.outline(
          label: trKey('shellLogout'),
          icon: ApIcons.logOut,
          busy: leaving,
          onPressed: onLogOut,
        ),
        Divider(height: 1, color: context.ap.line),
        Text(trKey('uiSettingsLeaveDeleteHint'), style: quiet),
        ApButton.danger(
          label: trKey('uiSettingsLeaveDelete'),
          onPressed: leaving ? null : onDelete,
        ),
      ],
    );
  }
}
