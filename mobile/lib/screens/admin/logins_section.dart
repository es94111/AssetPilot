import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import '../transactions/tx_tag_sheet.dart' show txOpenWeb;
import 'admin_attention.dart' show Json, adminMs, adminRows;
import 'admin_parts.dart';
import 'admin_words.dart';

/// 所有人的登入與失敗。匯出、刪除和更多篩選在網頁版。
class LoginsSection extends StatefulWidget {
  const LoginsSection({super.key});

  @override
  State<LoginsSection> createState() => _LoginsSectionState();
}

class _LoginsSectionState extends State<LoginsSection> {
  final _feed = Feed(
    () async => adminRows(await ApiClient.instance.adminLoginAudit()),
  );
  bool _failedOnly = false;
  int _shown = adminPage;

  @override
  void initState() {
    super.initState();
    unawaited(_feed.load());
  }

  @override
  void dispose() {
    _feed.dispose();
    super.dispose();
  }

  static bool _failed(Json log) => log['isSuccess'] == false;

  static String _who(Json log) {
    final email = '${log['email'] ?? ''}';
    return email.isEmpty ? trKey('uiAdminLoginsNobody') : email;
  }

  static String _place(Json log) {
    final code = '${log['country'] ?? ''}';
    return code == 'LOCAL'
        ? trKey('uiSettingsLoginsLocal')
        : countryWords(code);
  }

  static String _reason(Json log) =>
      _failed(log) ? loginReasonWords('${log['failureReason'] ?? ''}') : '';

  void _open(Json log) {
    String or(Object? value) => '${value ?? ''}'.isEmpty ? '—' : '$value';
    apShowSheet<void>(
      context,
      title: _who(log),
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: ValueList([
          (trKey('uiAdminLoginsTime'), exactWords(adminMs(log['loginAt']))),
          (
            trKey('uiAdminLoginsResult'),
            [
              trKey(_failed(log) ? 'uiAdminLoginsFailed' : 'uiAdminLoginsOk'),
              if (_reason(log).isNotEmpty) _reason(log),
            ].join('・'),
          ),
          (trKey('uiAdminUsersName'), or(log['displayName'])),
          (
            trKey('uiAdminLoginsHow'),
            adminMethodWords('${log['loginMethod'] ?? ''}'),
          ),
          (trKey('uiAdminLoginsIp'), or(log['ipAddress'])),
          (trKey('uiAdminLoginsPlace'), or(_place(log))),
          (trKey('uiAdminLoginsDevice'), or(log['device'])),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _feed,
    builder: (context, _) => SectionPage(
      title: trKey('uiAdminSectionsLogins'),
      about: trKey('uiAdminAboutLogins'),
      canWrite: true, // 這裡本來就只能看，不用再提醒一次。
      onRefresh: _feed.load,
      children: [
        ApSegmented<bool>(
          options: [
            (false, trKey('uiAdminRecordsAnyResult')),
            (true, trKey('uiAdminLoginsOnlyFailed')),
          ],
          value: _failedOnly,
          onChanged: (value) => setState(() {
            _failedOnly = value;
            _shown = adminPage;
          }),
        ),
        ...feedCards(_feed, (all) {
          final rows = _failedOnly ? all.where(_failed).toList() : all;
          if (rows.isEmpty) {
            return [
              ApCard(child: ApEmptyState(title: trKey('uiAdminLoginsNone'))),
            ];
          }
          return [
            ApCard.rows(
              dividerInset: 16,
              rows: [
                for (final log in rows.take(_shown))
                  SettingRow(
                    name: _who(log),
                    hint: [
                      adminMethodWords('${log['loginMethod'] ?? ''}'),
                      '${log['ipAddress'] ?? ''}',
                      if (_place(log).isNotEmpty) _place(log),
                    ].join('・'),
                    value: _failed(log) ? trKey('uiAdminLoginsFailed') : null,
                    valueNote: whenWords(adminMs(log['loginAt'])),
                    warn: _failed(log),
                    onTap: () => _open(log),
                  ),
              ],
            ),
            if (rows.length > _shown)
              ApButton.outline(
                label: trKey('uiAdminRecordsMore', {
                  'count': (rows.length - _shown).clamp(0, adminPage),
                }),
                onPressed: () => setState(() => _shown += adminPage),
              ),
          ];
        }),
        SettingGroup(
          title: trKey('uiAppAdminLoginsMore'),
          rows: [
            SettingRow(
              name: trKey('uiAppAdminLoginsWeb'),
              hint: trKey('uiAppAdminLoginsWebHint'),
              web: true,
              onTap: () => txOpenWeb(context, '/settings/admin?tab=logins'),
            ),
          ],
        ),
      ],
    ),
  );
}
