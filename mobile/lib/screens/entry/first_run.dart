import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api_client.dart';
import '../../ledger_invites.dart';
import '../onboarding_screen.dart';

const _seenKey = 'firstRunSeen';

/// 剛登入而且帳本還是空的，打開使用教學，讓新的人直接記第一筆。
///
/// 每個帳號在每台手機只會自動打開一次，之後從「更多」的「使用教學」看。
/// 讀不到資料時什麼都不做，不影響登入。
Future<void> offerFirstRun(NavigatorState navigator) async {
  final api = ApiClient.instance;
  try {
    final user = await api.me();
    final userId = '${user['id'] ?? ''}';
    final preferences = await SharedPreferences.getInstance();
    final seen = preferences.getStringList(_seenKey) ?? const [];
    if (userId.isEmpty || seen.contains(userId)) return;
    final invites = LedgerInvites.instance;
    final (reply, _) = await (
      api.transactions(pageSize: 1),
      invites.refresh(),
    ).wait;
    // 已經打開別的畫面、首頁有帳本邀請在等，或現在這本只能看，就不蓋上去，下次登入再說。
    if (reply.total == 0 &&
        (!navigator.mounted ||
            !api.isLoggedIn ||
            navigator.canPop() ||
            api.activeLedgerReadOnly ||
            invites.count > 0)) {
      return;
    }
    await preferences.setStringList(_seenKey, [...seen, userId]);
    if (reply.total == 0 &&
        navigator.mounted &&
        api.isLoggedIn &&
        !navigator.canPop()) {
      await navigator.push(
        OnboardingScreen.route(
          first: true,
          userId: userId,
          isAdmin: user['isAdmin'] == true,
        ),
      );
    }
  } catch (_) {
    // 斷線或伺服器忙：首頁會說明，這裡不用再說一次。
  }
}
