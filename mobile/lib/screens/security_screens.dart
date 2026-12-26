import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../models.dart';
import '../ui/ui.dart';
import 'entry/log_out.dart';
import 'ledger_screen.dart';
import 'plan/plan_widgets.dart' show PlanFailed, PlanStale;
import 'settings/account_safety.dart';
import 'settings/delete_account.dart';
import 'settings/login_devices.dart';
import 'settings/login_methods.dart';
import 'settings/profile_settings.dart';
import 'settings/safety_card.dart';
import 'settings/settings_feed.dart';
import 'settings/settings_parts.dart';
import 'transactions/tx_tag_sheet.dart' show txOpenWeb;
import 'transfer/transfer_screen.dart';

/// 帳號與安全：先說現在安不安全，再列登入方式、復原碼、裝置與紀錄，
/// 最後是個人資料、記帳習慣、登出與刪除帳號。順序和網頁相同。
class AccountSecurityScreen extends StatefulWidget {
  const AccountSecurityScreen({
    super.key,
    required this.onLoggedOut,
    this.onLedgerChanged,
  });

  final VoidCallback onLoggedOut;
  final VoidCallback? onLedgerChanged;

  @override
  State<AccountSecurityScreen> createState() => _AccountSecurityScreenState();
}

class _AccountSecurityScreenState extends State<AccountSecurityScreen>
    with WidgetsBindingObserver {
  final _feeds = AccountFeeds();
  late final _logins = Feed(
    () async => [
      for (final row in await ApiClient.instance.loginAudit())
        LoginAuditLog.fromJson((row as Map).cast<String, dynamic>()),
    ],
  );
  bool _leaving = false;

  /// 去瀏覽器新增 Passkey、產生復原碼了，回來時要重讀。
  bool _away = false;

  List<Feed<Object?>> get _all => [..._feeds.all, _logins];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(loadAll(_all));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _feeds.dispose();
    _logins.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_away) return;
    _away = false;
    unawaited(loadAll(_all));
  }

  /// 要在瀏覽器做的事：先說會打開瀏覽器、為什麼，同意才離開 App。
  Future<void> _onWeb(String title, String body) async {
    final go = await apConfirm(
      context,
      title: title,
      message: body,
      confirmLabel: trKey('uiAppSettingsOpenWeb'),
    );
    if (!go || !mounted) return;
    _away = true;
    await txOpenWeb(context, '/settings/account?open=security');
  }

  Future<void> _addPasskey() =>
      _onWeb(trKey('uiSettingsPasskeyAdd'), trKey('uiAppSettingsPasskeyWeb'));

  Future<void> _makeCodes() {
    final status = _feeds.codes.data;
    final again = status != null && status.generated && status.remaining > 0;
    return _onWeb(
      trKey(again ? 'uiSettingsCodesAgainTitle' : 'uiSettingsCodesMake'),
      [
        if (again) trKey('uiAppSettingsCodesOld', {'count': status.remaining}),
        trKey('uiAppSettingsCodesWeb'),
      ].join('\n'),
    );
  }

  Future<void> _linkGoogle() =>
      _onWeb(trKey('uiSettingsMethodsLink'), trKey('uiAppSettingsGoogleWeb'));

  Future<void> _logOut() async {
    await confirmLogOut(
      context,
      onStart: () => setState(() => _leaving = true),
      onLoggedOut: widget.onLoggedOut,
    );
    if (mounted) setState(() => _leaving = false);
  }

  void _openLedgers() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LedgerScreen(onLedgerChanged: widget.onLedgerChanged),
    ),
  );

  Future<List<LedgerOption>> _ledgers() async => [
    for (final row in await ApiClient.instance.ledgers())
      LedgerOption.fromJson((row as Map).cast<String, dynamic>()),
  ];

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiSettingsHomeAccount'),
    body: ListenableBuilder(
      listenable: Listenable.merge(_feeds.all),
      builder: (context, _) {
        final me = _feeds.me;
        final user = me.data;
        if (user == null) {
          return SettingsBody(
            onRefresh: () => loadAll(_all),
            first: [
              if (me.error != null)
                PlanFailed(error: me.error, onRetry: () => loadAll(_all))
              else ...[
                const ApCard(child: SettingBones(count: 2)),
                const ApCard(child: SettingBones(count: 4)),
              ],
            ],
          );
        }
        return SettingsBody(
          flex: const (3, 2),
          onRefresh: () => loadAll(_all),
          first: [
            if (me.error != null)
              PlanStale(
                error: me.error,
                at: me.savedAt,
                onRetry: me.loading ? null : me.load,
              ),
            SafetyCard(
              feeds: _feeds,
              onAddPasskey: _addPasskey,
              onMakeCodes: _makeCodes,
            ),
            LoginMethods(
              feeds: _feeds,
              onAddPasskey: _addPasskey,
              onLinkGoogle: _linkGoogle,
            ),
            RecoveryCodes(feed: _feeds.codes, onMake: _makeCodes),
            LoginDevices(feed: _feeds.sessions),
            LoginHistory(feed: _logins),
          ],
          second: [
            ProfileSettings(feed: me),
            HabitSettings(user: me),
            SettingGroup(
              title: trKey('uiSettingsDataTitle'),
              rows: [
                SettingRow(
                  name: trKey('uiSettingsDataExport'),
                  hint: trKey('uiSettingsDataExportHint'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const TransferScreen(),
                    ),
                  ),
                ),
              ],
            ),
            LeaveGroup(
              risky: _feeds.methods == 0,
              leaving: _leaving,
              onLogOut: _logOut,
              onDelete: () => deleteMyAccount(
                context,
                user: user,
                ledgers: _ledgers,
                onOpenLedgers: _openLedgers,
                onLoggedOut: widget.onLoggedOut,
              ),
            ),
          ],
        );
      },
    ),
  );
}
