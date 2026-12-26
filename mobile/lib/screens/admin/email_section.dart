import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/admin_service_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/confirm_dialog.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import 'admin_attention.dart' show Json;
import 'admin_parts.dart';
import 'service_parts.dart';

const _names = [
  'EMAIL_PROVIDER_PRIMARY',
  'EMAIL_PROVIDER_FALLBACK',
  'SMTP_HOST',
  'SMTP_PORT',
  'SMTP_USER',
  'SMTP_PASSWORD',
  'SMTP_FROM',
  'RESEND_API_KEY',
  'RESEND_FROM_EMAIL',
];

/// 有沒有任何一種寄信服務可以用。
bool mailReady(Json providers) =>
    '${providers['primary'] ?? ''}${providers['fallback'] ?? ''}'.isNotEmpty;

String _serviceName(Object? id) => switch ('${id ?? ''}') {
  '' => trKey('uiAdminValueUnset'),
  'smtp' => 'SMTP',
  'resend' => 'Resend',
  final other => other,
};

/// 寄信用哪個服務，以及寄一封測試信給自己。服務只能在主機上設定。
class EmailSection extends StatefulWidget {
  const EmailSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<EmailSection> createState() => _EmailSectionState();
}

class _EmailSectionState extends State<EmailSection> {
  final _email = Feed(ApiClient.instance.adminEmailProviders);

  /// 測試信會寄到自己登入用的信箱，寄之前要寫出是哪一個。
  final _me = Feed(
    () async => '${(await ApiClient.instance.me())['email'] ?? ''}',
  );

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _email.dispose();
    _me.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([_email, if (widget.canWrite) _me]);

  Future<void> _test() async {
    final to = _me.data ?? '';
    final confirmed = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiAppAdminMailAsk'),
        name: to.isEmpty ? trKey('uiAdminEmailTestHint') : to,
        effects: [trKey('uiAppAdminMailWhat')],
        action: trKey('uiAppSendTestGo'),
        danger: false,
        run: () async {},
      ),
    );
    if (!confirmed) return;
    await AdminJob.mail.start(() async {
      try {
        final reply = await ApiClient.instance.adminSendTestEmail();
        return (
          kind: NoticeKind.good,
          text: trKey('uiAdminEmailSent', {
            'to': '${reply['to'] ?? to}',
            'provider': _serviceName(reply['provider']),
          }),
        );
      } catch (error) {
        return mailProblem(error);
      }
    });
    if (mounted) unawaited(_email.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _email,
    builder: (context, _) => SectionPage(
      title: trKey('uiAdminSectionsEmail'),
      about: trKey('uiAdminAboutEmail'),
      canWrite: widget.canWrite,
      onRefresh: _load,
      children: feedCards(_email, (data) => [_services(data)]),
    ),
  );

  Widget _services(Json data) {
    final ready = mailReady(data);
    final configured = data['configured'] as Map? ?? const {};
    final alone = ready && '${data['fallback'] ?? ''}'.isEmpty;
    String state(String id) =>
        trKey(configured[id] == true ? 'uiAdminValueSet' : 'uiAdminValueUnset');
    return SettingGroup(
      title: trKey('uiAdminEmailTitle'),
      hint: trKey('uiAdminEmailHint'),
      foot: [
        if (!ready) SettingNotice(trKey('uiAdminEmailUnset')),
        ValueList([
          (trKey('uiAdminEmailPrimary'), _serviceName(data['primary'])),
          (
            trKey('uiAdminEmailFallback'),
            alone
                ? '${_serviceName('')}（${trKey('uiAdminEmailNoFallback')}）'
                : _serviceName(data['fallback']),
          ),
          ('SMTP', state('smtp')),
          ('Resend', state('resend')),
        ]),
        if (widget.canWrite && ready)
          JobRow(
            job: AdminJob.mail,
            working: trKey('uiAdminEmailSending'),
            button: (running) => ApButton.outline(
              label: trKey('uiAdminEmailTest'),
              icon: ApIcons.send,
              busy: running,
              onPressed: _test,
            ),
          ),
        if (widget.canWrite) HowTo(trKey('uiAdminEmailHowTo'), names: _names),
      ],
    );
  }
}
