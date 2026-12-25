import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'account_safety.dart';
import 'confirm_dialog.dart';
import 'settings_act.dart';
import 'settings_feed.dart';
import 'settings_parts.dart';
import 'settings_words.dart';

/// 一次先看幾筆，不然二十台裝置會把下面的東西推得很遠。
const _first = 4;

/// 清單的共同部分：重新讀取、讀不到、先看幾筆。
class _FeedGroup<T> extends StatefulWidget {
  const _FeedGroup({
    required this.title,
    required this.hint,
    required this.feed,
    required this.none,
    required this.unread,
    required this.all,
    required this.row,
  });

  final String title;
  final String hint;
  final Feed<List<T>> feed;
  final String none, unread;
  final String Function(int count) all;
  final Widget Function(T item) row;

  @override
  State<_FeedGroup<T>> createState() => _FeedGroupState<T>();
}

class _FeedGroupState<T> extends State<_FeedGroup<T>>
    with AutomaticKeepAliveClientMixin {
  /// 展開後捲過去再回來，還是展開的。
  @override
  bool get wantKeepAlive => _open;

  bool _open = false;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: widget.feed,
      builder: (context, _) {
        final feed = widget.feed;
        final items = feed.data;
        final some = items != null && items.isNotEmpty;
        return SettingGroup(
          title: widget.title,
          hint: some ? widget.hint : null,
          action: ReloadButton(feed, title: widget.title),
          rows: [
            if (some)
              for (final item in _open ? items : items.take(_first))
                widget.row(item),
          ],
          foot: [
            if (feed.error != null)
              UnreadNotice(widget.unread, onRetry: feed.load)
            else if (items == null)
              const SettingBones(count: 2)
            else if (!some)
              Text(
                widget.none,
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
            if (some && items.length > _first)
              FootLink(
                label: _open
                    ? trKey('uiSettingsShowLess')
                    : widget.all(items.length),
                onPressed: () {
                  setState(() => _open = !_open);
                  updateKeepAlive();
                },
              ),
          ],
        );
      },
    );
  }
}

/// 登入中的裝置。這一台用下面的「登出」離開，其他的可以從這裡登出。
class LoginDevices extends StatelessWidget {
  const LoginDevices({super.key, required this.feed});

  final Feed<List<LoginSession>> feed;

  String _detail(LoginSession item) => [
    trKey('uiSettingsSessionsAt', {'when': whenWords(item.loginAt)}),
    if (item.ip.isNotEmpty && item.ip != 'unknown')
      trKey('uiSettingsSessionsIp', {'ip': item.ip}),
  ].join('・');

  Future<void> _end(BuildContext context, LoginSession item) async {
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiSettingsSessionsEndTitle'),
        name: item.deviceName,
        detail: _detail(item),
        effects: [
          trKey('uiSettingsSessionsEffectNow'),
          trKey('uiSettingsSessionsEffectUnsent'),
          trKey('uiSettingsSessionsEffectMethod'),
        ],
        action: trKey('uiSettingsSessionsEnd'),
        run: () => goneIsDone(() => ApiClient.instance.revokeSession(item.id)),
        onUnsure: feed.load,
      ),
    );
    if (!done) return;
    feed.load();
    if (context.mounted) {
      apToast(
        context,
        trKey('uiSettingsSessionsDone', {'name': item.deviceName}),
      );
    }
  }

  @override
  Widget build(BuildContext context) => _FeedGroup<LoginSession>(
    title: trKey('uiSettingsSessionsTitle'),
    hint: trKey('uiSettingsSessionsHint'),
    feed: feed,
    none: trKey('settingsAccountNoSessions'),
    unread: trKey('uiSettingsSessionsUnread'),
    all: (count) => trKey('uiSettingsSessionsAll', {'count': count}),
    row: (item) => SettingRow(
      key: ValueKey('session-${item.id}'),
      name: item.deviceName,
      hint: _detail(item),
      value: item.current ? trKey('uiSettingsSessionsHere') : null,
      accent: true,
      trailing: item.current
          ? null
          : Semantics(
              label: trKey('uiSettingsSessionsEndName', {
                'name': item.deviceName,
              }),
              button: true,
              excludeSemantics: true,
              onTap: () => _end(context, item),
              child: ApButton.outline(
                label: trKey('uiSettingsSessionsEnd'),
                onPressed: () => _end(context, item),
              ),
            ),
    ),
  );
}

/// 最近的登入。只有成功的，失敗的由管理員看。
class LoginHistory extends StatelessWidget {
  const LoginHistory({super.key, required this.feed});

  final Feed<List<LoginAuditLog>> feed;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: feed,
    builder: (context, _) => _FeedGroup<LoginAuditLog>(
      title: trKey('uiSettingsLoginsTitle'),
      hint: trKey('uiSettingsLoginsHint', {'count': feed.data?.length ?? 0}),
      feed: feed,
      none: trKey('uiSettingsLoginsNone'),
      unread: trKey('uiSettingsLoginsUnread'),
      all: (count) => trKey('uiSettingsShowAll', {'count': count}),
      row: (item) {
        final place = item.country == 'LOCAL'
            ? trKey('uiSettingsLoginsLocal')
            : countryWords(item.country);
        return SettingRow(
          name: whenWords(item.loginAt),
          hint: [
            item.device.isEmpty
                ? trKey('uiSettingsDeviceUnknown')
                : item.device,
            if (place.isNotEmpty) place,
            if (item.ipAddress.isNotEmpty && item.ipAddress != 'unknown')
              trKey('uiSettingsSessionsIp', {'ip': item.ipAddress}),
            if (item.isAdminLogin) trKey('uiSettingsLoginsAdmin'),
          ].join('・'),
          value: trKey('uiSettingsLoginsWith', {
            'method': loginMethodWords(item.loginMethod),
          }),
        );
      },
    ),
  );
}

/// 復原碼還剩幾組。產生要在瀏覽器完成，內容只會在那裡顯示一次。
class RecoveryCodes extends StatelessWidget {
  const RecoveryCodes({super.key, required this.feed, required this.onMake});

  final Feed<CodeStatus> feed;
  final VoidCallback onMake;

  @override
  Widget build(BuildContext context) {
    final status = feed.data;
    final left = status?.remaining ?? 0;
    return SettingGroup(
      title: trKey('uiSettingsCodesTitle'),
      hint: trKey('uiSettingsCodesHint'),
      rows: [
        if (status != null)
          SettingRow(
            leading: left <= fewCodes
                ? Icon(ApIcons.triangleAlert, size: 20, color: context.ap.warn)
                : null,
            name: !status.generated
                ? trKey('uiSettingsCodesNone')
                : left == 0
                ? trKey('uiSettingsCodesUsedUp')
                : trKey('uiSettingsCodesLeft', {'count': left}),
            hint: status.generated && status.at != null
                ? trKey('uiSettingsCodesLeftHint', {
                    'total': status.total,
                    'day': dayWords(clockTime(status.at!)),
                  })
                : null,
          ),
      ],
      foot: [
        if (status == null && feed.error != null)
          UnreadNotice(trKey('uiAppSettingsCodesUnread'), onRetry: feed.load)
        else if (status == null)
          const SettingBones()
        else
          ApButton.outline(
            label: trKey(
              status.generated ? 'uiSettingsCodesAgain' : 'uiSettingsCodesMake',
            ),
            onPressed: onMake,
          ),
      ],
    );
  }
}
