import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../app.dart';
import '../l10n.dart';
import '../platform/notification_capture.dart';
import '../platform/platform_info.dart';
import '../platform/push_service.dart';
import '../platform/widget_snapshot_service.dart';
import '../ui/ui.dart';
import 'about/credits_screen.dart';
import 'about/legal_screen.dart';
import 'admin_screen.dart';
import 'categories_screen.dart';
import 'changelog_screen.dart';
import 'ledger_screen.dart';
import 'notification_capture_screens.dart';
import 'report_schedule_screen.dart';
import 'security_screens.dart';
import 'settings/account_safety.dart';
import 'settings/ai/ai_tools_screen.dart';
import 'settings/api/api_screen.dart';
import 'settings/phone_notifications_screen.dart';
import 'settings/settings_feed.dart';
import 'settings/settings_parts.dart';
import 'tags/tags_screen.dart';
import 'transfer/transfer_screen.dart';

/// 設定的首頁：每一項在哪裡、現在是什麼。分組和順序與網頁相同；
/// 外觀、漲跌顏色、隱藏金額在這裡就能改。
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.onLoggedOut,
    this.onLedgerChanged,
  });

  final VoidCallback onLoggedOut;

  /// 換了帳本，App 其他頁要重新讀取。
  final VoidCallback? onLedgerChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _api = ApiClient.instance;
  final _account = AccountFeeds();
  late final _ledgers = Feed(
    () async => [
      for (final row in await _api.ledgers())
        LedgerOption.fromJson((row as Map).cast<String, dynamic>()),
    ],
  );

  /// 啟用中的報表寄送有幾份。
  late final _mails = Feed(
    () async => (await _api.reportSchedules())
        .where((row) => row is Map && row['enabled'] == true)
        .length,
  );

  /// 這支手機收不收得到通知。
  late final _phone = Feed(readPhonePush);

  /// 桌面小工具要不要隱藏金額，只有 iPhone 有。
  late final _widgetHidden = Feed(WidgetSnapshotService.readHideAmounts);

  @override
  void initState() {
    super.initState();
    if (PlatformInfo.isIOS) unawaited(_widgetHidden.load());
    unawaited(_load());
  }

  @override
  void dispose() {
    _account.dispose();
    _ledgers.dispose();
    _mails.dispose();
    _phone.dispose();
    _widgetHidden.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([..._account.all, _ledgers, _mails, _phone]);

  /// 打開下一頁，回來時重讀，右邊的值才會是新的。
  Future<void> _push(Widget page) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) unawaited(_load());
  }

  String _ledgerName() {
    final id = _api.activeLedgerId;
    if (_api.isPersonalLedger) return trKey('ledgerPersonal');
    return _ledgers.data
            ?.where((ledger) => ledger.id == id)
            .firstOrNull
            ?.displayName ??
        trKey('uiShellTabsLedgers');
  }

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiShellNavSettings'),
    body: ListenableBuilder(
      listenable: Listenable.merge([
        ..._account.all,
        _ledgers,
        _mails,
        _phone,
        NotificationCapturePlatform.supported,
        NotificationCapturePlatform.snapshot,
        _api.activeLedgerReadOnlyChanges,
      ]),
      builder: (context, _) => SettingsBody(
        onRefresh: _load,
        first: [_you(), _look(), _books()],
        second: [_links(), _site()],
      ),
    ),
  );

  Widget _you() {
    final safety = _account.safety;
    final devices = _account.sessions.data?.length;
    final mails = _mails.data;
    final owner = _account.me.data?.id;
    return SettingGroup(
      title: trKey('uiSettingsHomeYou'),
      rows: [
        SettingRow(
          name: trKey('uiSettingsHomeAccount'),
          hint: trKey('uiSettingsHomeAccountHint'),
          value: safety?.short,
          warn: safety != null && !safety.fine,
          valueNote: devices == null || devices == 0
              ? null
              : trKey('uiAppSettingsDevices', {'count': devices}),
          onTap: () => _push(
            AccountSecurityScreen(
              onLoggedOut: widget.onLoggedOut,
              onLedgerChanged: widget.onLedgerChanged,
            ),
          ),
        ),
        SettingRow(
          name: trKey('uiReportsSchedule'),
          hint: trKey('uiAppSettingsMailHint'),
          value: mails == null
              ? null
              : mails == 0
              ? trKey('uiAppSettingsMailNone')
              : trKey('uiAppSettingsMailCount', {'count': mails}),
          onTap: () => _push(const ReportScheduleScreen()),
        ),
        SettingRow(
          name: trKey('uiAppSettingsPush'),
          hint: trKey('uiAppSettingsPushHint'),
          value: switch (_phone.data?.state) {
            PushState.on => trKey('uiSettingsHomePushOn'),
            PushState.off => trKey('uiSettingsHomePushOff'),
            PushState.blocked => trKey('uiAppPushBlockedShort'),
            PushState.siteClosed => trKey('uiAppPushClosedShort'),
            null => null,
          },
          warn: _phone.data?.state == PushState.blocked,
          onTap: () => _push(const PhoneNotificationsScreen()),
        ),
        if (NotificationCapturePlatform.supported.value && owner != null)
          SettingRow(
            name: trKey('notificationCaptureTitle'),
            hint: trKey('uiAppSettingsCaptureHint'),
            value: trKey(
              NotificationCapturePlatform.snapshot.value.revision != null
                  ? 'uiSettingsHomePushOn'
                  : 'uiSettingsHomePushOff',
            ),
            onTap: () =>
                _push(NotificationCaptureSettingsScreen(ownerId: owner)),
          ),
        SettingRow(
          name: trKey('uiSettingsHomeLedgers'),
          hint: trKey('uiSettingsHomeLedgersHint'),
          value: _ledgerName(),
          valueNote: _api.activeLedgerReadOnly
              ? trKey('uiShellReadOnly')
              : null,
          onTap: () =>
              _push(LedgerScreen(onLedgerChanged: widget.onLedgerChanged)),
        ),
      ],
    );
  }

  /// 按了馬上生效，只記在這台裝置。
  Widget _look() => SettingGroup(
    title: trKey('uiSettingsHomeLook'),
    hint: trKey('uiSettingsHomeLookHint'),
    rows: [
      const _ThemeRow(),
      const ApGainColorSetting(),
      ValueListenableBuilder(
        valueListenable: amountsHidden,
        builder: (_, hidden, _) => ApSwitchRow(
          title: trKey('uiAppHideAmounts'),
          subtitle: trKey('uiAppMoreHideHint'),
          value: hidden,
          onChanged: setAmountsHidden,
        ),
      ),
      if (PlatformInfo.isIOS)
        ListenableBuilder(
          listenable: _widgetHidden,
          builder: (_, _) => ApSwitchRow(
            title: trKey('uiAppSettingsWidget'),
            subtitle: trKey('uiAppSettingsWidgetHint'),
            value: _widgetHidden.data ?? true,
            onChanged: (hide) async {
              _widgetHidden.put(hide);
              await WidgetSnapshotService.setHideAmounts(hide);
              if (mounted) unawaited(_widgetHidden.load());
            },
          ),
        ),
    ],
  );

  Widget _books() => SettingGroup(
    title: trKey('uiSettingsHomeBooks'),
    rows: [
      SettingRow(
        name: trKey('uiShellTabsCategories'),
        hint: trKey('uiSettingsHomeCategoriesHint'),
        onTap: () => _push(const CategoriesScreen()),
      ),
      SettingRow(
        name: trKey('uiShellTabsTags'),
        hint: trKey('uiSettingsHomeTagsHint'),
        onTap: () => _push(const TagsScreen()),
      ),
      SettingRow(
        name: trKey('uiShellTabsTransfer'),
        hint: trKey('uiSettingsHomeTransferHint'),
        onTap: () => _push(const TransferScreen()),
      ),
    ],
  );

  Widget _links() => SettingGroup(
    title: trKey('uiSettingsHomeLinks'),
    rows: [
      SettingRow(
        name: trKey('uiShellTabsAi'),
        hint: trKey('uiSettingsHomeAiHint'),
        onTap: () => _push(const AiToolsScreen()),
      ),
      SettingRow(
        name: trKey('uiShellTabsApi'),
        hint: trKey('uiSettingsHomeApiHint'),
        onTap: () => _push(const ApiIntegrationScreen()),
      ),
    ],
  );

  Widget _site() {
    final user = _account.me.data;
    return SettingGroup(
      title: trKey('uiSettingsHomeSite'),
      rows: [
        if (user != null && user.isAdmin)
          SettingRow(
            name: trKey('uiShellTabsAdmin'),
            hint: trKey('uiSettingsHomeAdminHint'),
            value: trKey(
              user.isSuperAdmin ? 'uiAdminRoleSuper' : 'uiAdminRoleReadonly',
            ),
            onTap: () => _push(AdminScreen(canWrite: user.isSuperAdmin)),
          ),
        SettingRow(
          name: trKey('shellVersionInfo'),
          hint: trKey('uiAppSettingsVersionHint'),
          onTap: () => _push(const ChangelogScreen()),
        ),
        SettingRow(
          name: trKey('uiShellMoreCredits'),
          onTap: () => _push(const CreditsScreen()),
        ),
        SettingRow(
          name: trKey('uiShellMorePrivacy'),
          onTap: () => _push(const LegalScreen(LegalDocument.privacy)),
        ),
        SettingRow(
          name: trKey('uiShellMoreTerms'),
          onTap: () => _push(const LegalScreen(LegalDocument.terms)),
        ),
      ],
    );
  }
}

/// 淺色、深色、跟隨系統。
class _ThemeRow extends StatelessWidget {
  const _ThemeRow();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: themeMode,
    builder: (context, mode, _) {
      final name = Text(trKey('uiShellThemeTitle'), style: ApType.row);
      final options = [
        (ThemeMode.light, trKey('uiShellThemeLight')),
        (ThemeMode.dark, trKey('uiShellThemeDark')),
        (ThemeMode.system, trKey('uiShellThemeSystem')),
      ];
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: bigText(context)
            // 字放得很大時三個字詞擠不進一排，改成一項一行。
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  name,
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (option, label) in options)
                        ApChip(
                          label: label,
                          selected: option == mode,
                          onTap: () => setThemeMode(option),
                        ),
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  name,
                  const SizedBox(width: 16),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: ApSegmented<ThemeMode>(
                          options: options,
                          value: mode,
                          onChanged: setThemeMode,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      );
    },
  );
}
