import 'package:material_ui/material_ui.dart';

import '../../api/push_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import 'confirm_dialog.dart';
import 'settings_act.dart';
import 'settings_feed.dart';
import 'settings_parts.dart';
import 'settings_words.dart';

// 從瀏覽器的識別文字認出系統與瀏覽器，和網頁的 shared/device.ts 相同。
// 順序重要：Edge 和 Chrome 的內容也含有其他瀏覽器的名稱。
final _systems = [
  (RegExp('iPhone'), 'iPhone'),
  (RegExp('iPad'), 'iPad'),
  (RegExp('Android'), 'Android'),
  (RegExp('Windows'), 'Windows'),
  (RegExp('CrOS'), 'Chromebook'),
  (RegExp('Mac OS X|Macintosh'), 'Mac'),
  (RegExp('Linux|X11'), 'Linux'),
];
final _browsers = [
  (RegExp(r'Edg(e|A|iOS)?/'), 'Edge'),
  (RegExp(r'OPR/|Opera'), 'Opera'),
  (RegExp('SamsungBrowser'), 'Samsung Internet'),
  (RegExp(r'Firefox/|FxiOS'), 'Firefox'),
  (RegExp(r'Chrome/|CriOS'), 'Chrome'),
  (RegExp(r'Safari/'), 'Safari'),
];

/// 例如「Windows · Chrome」。
String browserName(String agent) {
  final parts = [
    for (final list in [_systems, _browsers])
      ?list.where((item) => item.$1.hasMatch(agent)).firstOrNull?.$2,
  ];
  return parts.isEmpty ? trKey('uiSettingsDeviceUnknown') : parts.join(' · ');
}

/// 伺服器明確說送不出去時，把原因寫成看得懂的話。這不是「沒收到回應」。
Future<T> tellPushProblem<T>(Future<T> Function() send) async {
  try {
    return await send();
  } on ApiException catch (error) {
    throw switch (error.code) {
      'NoSubscription' => ApiException(409, trKey('uiAppPushTestNone')),
      'PushFailed' => ApiException(
        409,
        trKey('uiSettingsNotifyTestFailed', {'reason': error.message}),
      ),
      _ => error,
    };
  }
}

/// 收得到通知的裝置：這支手機和打開過通知的瀏覽器。可以拿掉，也能傳一則測試到瀏覽器。
class PushDevices extends StatefulWidget {
  const PushDevices({
    super.key,
    required this.browsers,
    required this.phoneName,
    required this.othersNote,
    required this.onRemovePhone,
  });

  /// 內容是 null 時，網站沒有開放瀏覽器的通知。
  final Feed<({List<PushBrowser>? list})> browsers;

  /// 這支手機收得到通知時才有。
  final String? phoneName;

  /// 要不要說明別支手機在哪裡處理。
  final bool othersNote;

  /// 關掉這支手機的通知。正在打開或關掉時是 null。
  final VoidCallback? onRemovePhone;

  @override
  State<PushDevices> createState() => _PushDevicesState();
}

class _PushDevicesState extends State<PushDevices>
    with AutomaticKeepAliveClientMixin {
  /// 一次先看幾個，最多可以有二十個。
  static const _first = 4;

  final _test = Act();
  bool _open = false;

  /// 測試通知送到幾個瀏覽器。
  int? _sent;

  /// 展開的清單和測試的結果，捲過去再回來還在。
  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _test.dispose();
    super.dispose();
  }

  Future<void> _sendTest() async {
    setState(() => _sent = null);
    int? sent;
    final done = await _test.run(
      () => tellPushProblem(
        () async => sent = await ApiClient.instance.testPushBrowsers(),
      ),
      unsure: trKey('uiSettingsNotifyTestUnsure'),
    );
    if (!mounted) return;
    if (done) setState(() => _sent = sent);
    // 送到的時間變了；送不到的也可能已經被伺服器停掉或拿掉。
    await widget.browsers.load();
  }

  Future<void> _remove(PushBrowser item) async {
    final name = browserName(item.agent);
    final feed = widget.browsers;
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiSettingsNotifyRemoveTitle'),
        name: name,
        detail: trKey('uiSettingsNotifySince', {
          'when': whenWords(item.createdAt),
        }),
        effects: [
          trKey('uiSettingsNotifyRemoveEffect'),
          trKey('uiSettingsNotifyRemoveKeep'),
          trKey('uiSettingsNotifyRemoveAgain'),
        ],
        action: trKey('uiSettingsNotifyRemove'),
        run: () =>
            goneIsDone(() => ApiClient.instance.removePushBrowser(item.id)),
        onUnsure: feed.load,
      ),
    );
    if (!done || !mounted) return;
    setState(() => _sent = null);
    apToast(context, trKey('uiSettingsNotifyRemoved', {'name': name}));
    await feed.load();
  }

  Widget _button(String name, VoidCallback? onPressed) => Semantics(
    container: true, // 只有一台時也不和旁邊的字念成一段
    label: trKey('uiSettingsNotifyRemoveName', {'name': name}),
    button: true,
    enabled: onPressed != null,
    excludeSemantics: true,
    onTap: onPressed,
    child: ApButton.outline(
      label: trKey('uiSettingsNotifyRemove'),
      onPressed: onPressed,
    ),
  );

  Widget _row(PushBrowser item) {
    final name = browserName(item.agent);
    return SettingRow(
      key: ValueKey('push-${item.id}'),
      leading: item.stopped
          ? Icon(ApIcons.triangleAlert, size: 20, color: context.ap.warn)
          : null,
      name: name,
      hint: item.stopped
          ? trKey('uiSettingsNotifyDead')
          : item.lastAt != null
          ? trKey('uiSettingsNotifyLast', {'when': whenWords(item.lastAt!)})
          : [
              trKey('uiSettingsNotifySince', {
                'when': whenWords(item.createdAt),
              }),
              trKey('uiSettingsNotifyNever'),
            ].join('・'),
      trailing: _button(name, () => _remove(item)),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.browsers, _test]),
      builder: (context, _) => _group(context),
    );
  }

  Widget _group(BuildContext context) {
    final feed = widget.browsers;
    final known = feed.data;
    final list = known?.list ?? const <PushBrowser>[];
    final phone = widget.phoneName;
    final some = list.isNotEmpty || phone != null;
    final gray = ApType.body.copyWith(color: context.ap.text2);
    return SettingGroup(
      title: trKey('uiSettingsNotifyDevices'),
      hint: some ? trKey('uiSettingsNotifyDevicesHint') : null,
      action: some
          ? ReloadButton(feed, title: trKey('uiSettingsNotifyDevices'))
          : null,
      rows: [
        if (phone != null)
          SettingRow(
            key: const ValueKey('push-phone'),
            name: phone,
            hint: [
              trKey('uiAppPushPhone'),
              trKey('uiSettingsHomePushOn'),
            ].join('・'),
            trailing: _button(phone, widget.onRemovePhone),
          ),
        for (final item in _open ? list : list.take(_first)) _row(item),
        if (known?.list != null && !some)
          SettingRow(
            name: trKey('uiSettingsNotifyDevicesNone'),
            hint: trKey('uiSettingsNotifyDevicesNoneHint'),
          ),
      ],
      foot: [
        if (list.length > _first)
          FootLink(
            label: _open
                ? trKey('uiSettingsShowLess')
                : trKey('uiSettingsSessionsAll', {'count': list.length}),
            onPressed: () => setState(() => _open = !_open),
          ),
        if (feed.error case final error?)
          error is ApiException && (error.serverOld || error.statusCode == 404)
              ? SettingNotice(
                  trKey('uiAppOldServerBody'),
                  title: trKey('uiAppOldServerTitle'),
                  kind: NoticeKind.info,
                )
              : UnreadNotice(
                  trKey('uiSettingsNotifyDevicesUnread'),
                  onRetry: feed.load,
                )
        else if (known == null)
          const SettingBones(count: 2)
        else if (known.list == null)
          SettingNotice(trKey('uiAppPushWebClosed'), kind: NoticeKind.info),
        if (list.isNotEmpty) ...[
          Text(trKey('uiAppPushTestWebHint'), style: gray),
          ApButton.outline(
            label: trKey('uiAppPushTestWeb'),
            busy: _test.busy,
            onPressed: _sendTest,
          ),
        ],
        if (_sent case final count?)
          SettingNotice(
            trKey('uiSettingsNotifyTestSent', {'count': count}),
            kind: NoticeKind.good,
            live: true,
          ),
        if (_test.problem case final problem?) ProblemNotice(problem),
        if (widget.othersNote && known != null)
          Text(trKey('uiAppPushOtherPhones'), style: gray),
      ],
    );
  }
}
