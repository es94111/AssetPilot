import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/admin_service_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/phone_notifications_screen.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import 'admin_attention.dart' show Json;
import 'admin_parts.dart';
import 'service_parts.dart';

/// 瀏覽器推播和手機通知能不能用。金鑰只能在主機上設定，每個人要收哪些在自己的設定。
class PushSection extends StatefulWidget {
  const PushSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<PushSection> createState() => _PushSectionState();
}

class _PushSectionState extends State<PushSection> {
  final _browser = Feed(ApiClient.instance.adminBrowserPush);
  final _phones = Feed(ApiClient.instance.pushDevice);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _browser.dispose();
    _phones.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([_browser, _phones]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_browser, _phones]),
    builder: (context, _) => SectionPage(
      title: trKey('uiAdminSectionsPush'),
      about: trKey('uiAdminAboutPush'),
      canWrite: widget.canWrite,
      onRefresh: _load,
      children: [
        ...feedCards(_browser, (data) => [_web(data)]),
        ...feedCards(_phones, (data) => [_app(data)]),
      ],
    ),
  );

  Widget _web(Json data) {
    final on = data['enabled'] == true;
    return SettingGroup(
      title: trKey('uiAdminPushTitle'),
      hint: trKey('uiAdminPushHint'),
      foot: [
        if (!on) SettingNotice(trKey('uiAdminPushBroken')),
        ValueList([
          (
            trKey('uiAdminPushKey'),
            trKey(on ? 'uiAdminValueSet' : 'uiAdminPushNoKey'),
          ),
        ]),
        if (on)
          Text(
            trKey('uiAdminPushKeyNote'),
            style: ApType.sub.copyWith(color: context.ap.text2),
          ),
        if (widget.canWrite)
          HowTo(
            trKey('uiAdminPushHowTo'),
            names: const ['VAPID_PUBLIC_KEY', 'VAPID_PRIVATE_KEY', 'APP_URL'],
          ),
      ],
    );
  }

  Widget _app(Json data) {
    final android = data['android'] == true, ios = data['ios'] == true;
    String state(bool on) =>
        trKey(on ? 'uiAdminValuePushOn' : 'uiAdminValueUnset');
    return SettingGroup(
      title: trKey('uiAppSettingsPush'),
      hint: trKey('uiAppAdminPhoneHint'),
      foot: [
        ValueList([('Android', state(android)), ('iPhone', state(ios))]),
        if (android || ios)
          ApButton.outline(
            label: trKey('uiAppAdminPhoneTry'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PhoneNotificationsScreen(),
              ),
            ),
          ),
        if (widget.canWrite)
          HowTo(
            trKey('uiAppAdminPhoneHowTo'),
            names: const [
              'FCM_SERVICE_ACCOUNT',
              'FCM_APP_ID',
              'FCM_API_KEY',
              'APNS_KEY',
              'APNS_KEY_ID',
              'APNS_TEAM_ID',
              'APNS_TOPIC',
            ],
          ),
      ],
    );
  }
}
