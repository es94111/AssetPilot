import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../api/push_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../platform/platform_info.dart';
import '../../platform/push_service.dart';
import '../../ui/ui.dart';
import 'confirm_dialog.dart';
import 'push_devices.dart';
import 'settings_act.dart';
import 'settings_feed.dart';
import 'settings_parts.dart';

/// 這個人在這支手機的通知狀態。
typedef PhonePush = ({String userId, PushState state});

Future<PhonePush> readPhonePush() async {
  final me = await ApiClient.instance.me();
  final userId = '${me['id'] ?? ''}';
  return (userId: userId, state: await PushService.instance.state(userId));
}

/// 手機通知：這支手機要不要通知、通知哪些、還有哪些裝置會收到，也能傳一則看看。
class PhoneNotificationsScreen extends StatefulWidget {
  const PhoneNotificationsScreen({super.key});

  @override
  State<PhoneNotificationsScreen> createState() =>
      _PhoneNotificationsScreenState();
}

class _PhoneNotificationsScreenState extends State<PhoneNotificationsScreen>
    with WidgetsBindingObserver {
  final _api = ApiClient.instance;
  final _push = PushService.instance;
  final _phone = Feed(readPhonePush);
  late final _kinds = Feed(_api.pushPreferences);
  late final _browsers = Feed(() async => (list: await _api.pushBrowsers()));
  final _act = Act(), _kindAct = Act();

  /// 剛按下、還在處理的開關，先照要變成的樣子顯示。
  bool? _turning;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phone.dispose();
    _kinds.dispose();
    _browsers.dispose();
    _act.dispose();
    _kindAct.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([_phone, _kinds, _browsers]);

  /// 從系統設定回來，權限可能改了。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_act.busy) {
      unawaited(_afterSettings());
    }
  }

  Future<void> _afterSettings() async {
    final phone = _phone.data;
    if (phone?.state == PushState.blocked) await _push.sync(phone!.userId);
    if (mounted) await _phone.load();
  }

  Future<void> _turn(PhonePush phone, bool on) async {
    setState(() => _turning = on);
    final done = await _act.run(() async {
      try {
        on
            ? await _push.turnOn(phone.userId)
            : await _push.turnOff(phone.userId);
      } on PushDenied {
        throw ApiException(409, trKey('uiAppPushNotAsked'));
      } on PushRegisterFailed catch (error) {
        throw ApiException(
          409,
          trKey('uiAppPushFailed', {'reason': error.reason}),
        );
      }
    }, onUnsure: _phone.load);
    await _phone.load();
    if (!mounted) return;
    setState(() => _turning = null);
    // 被擋住時，下面會說到哪裡打開，不用再說一次沒有成功。
    if (!done && _phone.data?.state == PushState.blocked) _act.clear();
    if (done) {
      apToast(
        context,
        trKey(on ? 'uiAppPushTurnedOn' : 'uiAppPushTurnedOff'),
        kind: ApToastKind.success,
      );
    }
  }

  /// 從裝置清單拿掉這支手機，和關掉上面的開關一樣。
  Future<void> _remove(PhonePush phone, String name) async {
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiSettingsNotifyRemoveTitle'),
        name: name,
        detail: trKey('uiAppPushPhone'),
        effects: [
          trKey('uiSettingsNotifyRemoveEffect'),
          trKey('uiSettingsNotifyRemoveKeep'),
          trKey('uiAppPushRemoveAgain'),
        ],
        action: trKey('uiSettingsNotifyRemove'),
        run: () => _push.turnOff(phone.userId),
        onUnsure: _phone.load,
      ),
    );
    if (!done || !mounted) return;
    _act.clear();
    apToast(context, trKey('uiAppPushTurnedOff'));
    await _phone.load();
  }

  Future<void> _test() async {
    final done = await _act.run(
      () => tellPushProblem(_api.testPushDevice),
      unsure: trKey('uiAppPushTestUnsure'),
    );
    if (!mounted) return;
    // 送不到的可能已經被伺服器拿掉，開關要跟著變，才能再打開。
    if (!done) return _phone.load();
    apToast(context, trKey('uiAppPushTestSent'), kind: ApToastKind.success);
  }

  Future<void> _setKind(String kind, String name, bool on) async {
    final before = _kinds.data;
    if (before == null) return;
    _kinds.put({...before, kind: on});
    final done = await _kindAct.run(
      () async => _kinds.put(await _api.setPushPreference(kind, on)),
    );
    if (!mounted) return;
    if (done) {
      apToast(
        context,
        trKey(on ? 'uiSettingsNotifyKindOn' : 'uiSettingsNotifyKindOff', {
          'name': name,
        }),
      );
    } else {
      _kinds.put(before);
      unawaited(_kinds.load());
    }
  }

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiAppSettingsPush'),
    body: ListenableBuilder(
      listenable: Listenable.merge([_phone, _kinds, _act, _kindAct]),
      builder: (context, _) => SettingsBody(
        onRefresh: _load,
        first: [_thisPhone(), _which()],
        second: [_devices()],
      ),
    ),
  );

  Widget _thisPhone() {
    final phone = _phone.data;
    final on = _turning ?? phone?.state == PushState.on;
    return SettingGroup(
      title: trKey('uiAppPushPhone'),
      rows: [
        if (phone != null && phone.state != PushState.siteClosed)
          ApSwitchRow(
            title: trKey('uiAppPushSwitch'),
            subtitle: trKey('uiAppPushSwitchHint'),
            value: on,
            onChanged: _act.busy || phone.state == PushState.blocked
                ? null
                : (next) => _turn(phone, next),
          ),
      ],
      foot: [
        if (phone == null)
          _phone.error == null
              ? const SettingBones()
              : UnreadNotice(
                  trKey('uiSettingsNotifyUnread'),
                  onRetry: _phone.load,
                ),
        if (phone?.state == PushState.siteClosed)
          SettingNotice(trKey('uiAppPushClosed'), kind: NoticeKind.info),
        if (phone?.state == PushState.blocked)
          SettingNotice(
            trKey('uiAppPushBlocked'),
            live: true,
            action: ApButton.outline(
              label: trKey('uiAppPushOpenSettings'),
              onPressed: _push.openSettings,
            ),
          ),
        if (_act.problem case final problem?) ProblemNotice(problem),
        if (phone?.state == PushState.on)
          ApButton.outline(
            label: trKey('uiSettingsNotifyTest'),
            onPressed: _act.busy ? null : _test,
          ),
      ],
    );
  }

  Widget _devices() {
    final phone = _phone.data;
    final name = trKey('uiAppPushPhoneName', {
      'system': PlatformInfo.isIOS ? 'iOS' : 'Android',
    });
    return PushDevices(
      browsers: _browsers,
      phoneName: phone?.state == PushState.on ? name : null,
      othersNote: phone != null && phone.state != PushState.siteClosed,
      onRemovePhone: phone == null || _act.busy
          ? null
          : () => _remove(phone, name),
    );
  }

  Widget _which() {
    final kinds = _kinds.data;
    return SettingGroup(
      title: trKey('uiSettingsNotifyKinds'),
      hint: trKey('uiAppPushKindsHint'),
      rows: [
        if (kinds != null)
          for (final (kind, name, hint) in const [
            ('bill_due', 'uiSettingsNotifyBill', 'uiSettingsNotifyBillHint'),
            (
              'budget_exceeded',
              'uiSettingsNotifyBudget',
              'uiSettingsNotifyBudgetHint',
            ),
            (
              'dividend',
              'uiSettingsNotifyDividend',
              'uiSettingsNotifyDividendHint',
            ),
            ('ledger', 'uiSettingsNotifyShared', 'uiSettingsNotifySharedHint'),
          ])
            // 比較舊的伺服器還沒有的種類就不列。
            if (kinds[kind] case final on?)
              ApSwitchRow(
                title: trKey(name),
                subtitle: trKey(hint),
                value: on,
                onChanged: _kindAct.busy
                    ? null
                    : (on) => _setKind(kind, trKey(name), on),
              ),
      ],
      foot: [
        if (kinds == null)
          _kinds.error == null
              ? const SettingBones(count: 4)
              : UnreadNotice(
                  trKey('uiSettingsNotifyKindsUnread'),
                  onRetry: _kinds.load,
                ),
        if (_kindAct.problem case final problem?) ProblemNotice(problem),
      ],
    );
  }
}
