import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../apple_auth.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'account_safety.dart';
import 'confirm_dialog.dart';
import 'confirm_identity.dart';
import 'edit_sheet.dart';
import 'settings_act.dart';
import 'settings_feed.dart';
import 'settings_parts.dart';
import 'settings_words.dart';

/// 登入方式：Google、Apple 與每一把 Passkey。
///
/// 解除與刪除時，伺服器會擋下最後一種。綁定 Google 在 [linkGoogle]；
/// 新增 Passkey 要在瀏覽器完成，由帳號頁先說明再打開。
class LoginMethods extends StatelessWidget {
  const LoginMethods({
    super.key,
    required this.feeds,
    required this.onAddPasskey,
    required this.onLinkGoogle,
  });

  final AccountFeeds feeds;
  final VoidCallback onAddPasskey, onLinkGoogle;

  void _refresh() => loadAll([feeds.me, feeds.passkeys]);

  Future<void> _unlink(
    BuildContext context,
    String provider,
    Future<void> Function() unlink, {
    required bool only,
    bool verifyIdentity = false,
  }) async {
    if (!only && verifyIdentity) {
      if (!await confirmIdentity(context) || !context.mounted) return;
    }
    final google = provider == 'Google';
    final done = await askAndRun(
      context,
      Confirmation(
        title: google
            ? trKey('uiSettingsMethodsUnlinkTitle')
            : trKey('mobileDynamicUnlinkProvider', {'provider': provider}),
        effects: google
            ? [
                trKey('uiSettingsMethodsUnlinkEffectsLogin'),
                trKey('uiSettingsMethodsUnlinkEffectsKeep'),
                trKey('uiSettingsMethodsUnlinkEffectsAgain'),
              ]
            : [
                trKey('mobileDynamicConfirmUnlinkProvider', {
                  'provider': provider,
                }),
              ],
        blocked: only
            ? trKey(
                google
                    ? 'uiSettingsMethodsUnlinkBlocked'
                    : 'uiSettingsPasskeyLastBlocked',
              )
            : null,
        action: trKey('uiSettingsMethodsUnlink'),
        run: unlink,
        onUnsure: _refresh,
      ),
    );
    if (!done) return;
    _refresh();
    if (context.mounted) {
      apToast(
        context,
        google
            ? trKey('uiSettingsMethodsUnlinked')
            : trKey('mobileLegacyUnlinked'),
      );
    }
  }

  /// iPhone 可以直接用系統的視窗綁定 Apple，不必離開 App。
  Future<void> _linkApple(BuildContext context) async {
    try {
      if (!await confirmIdentity(context) || !context.mounted) return;
      final clientId = await ApiClient.instance.appleClientId();
      if (clientId == null) throw ApiException(400, trKey('uiSettingsFailed'));
      await AppleAuth.link(
        clientId: clientId,
        baseUrl: ApiClient.instance.baseUrl,
      );
      _refresh();
      if (context.mounted) apToast(context, trKey('mobileLegacyLinked'));
    } catch (error) {
      if (!context.mounted || AppleAuth.isUserCancelled(error)) return;
      apToast(context, actProblem(error).text, kind: ApToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = feeds.me.data;
    final keys = feeds.passkeys.data;
    final open = feeds.options.data;
    final googleLinked = user?.googleLinked ?? false;
    // Google 是唯一的登入方式，解除後就進不來了。
    final onlyGoogle = open?.google == true && feeds.methods == 1;
    final status = googleLinked
        ? trKey(
            open?.google == false
                ? 'uiSettingsMethodsGoogleIdle'
                : 'uiSettingsMethodsGoogleOn',
          )
        : open == null && feeds.options.error != null
        ? trKey('uiSettingsMethodsGoogleUnread')
        : open?.google == false
        ? trKey('uiSettingsMethodsGoogleClosed')
        : trKey('uiSettingsMethodsGoogleOff');
    final apple =
        user != null &&
        (user.appleLinked ||
            (AppleAuth.isSupported && open?.appleNative == true));
    return SettingGroup(
      title: trKey('uiSettingsMethodsTitle'),
      hint: trKey('uiSettingsMethodsHint'),
      rows: [
        if (user != null)
          SettingRow(
            name: 'Google',
            hint: status,
            trailing: googleLinked
                ? ApButton.outline(
                    label: trKey('uiSettingsMethodsUnlink'),
                    onPressed: () => _unlink(
                      context,
                      'Google',
                      ApiClient.instance.unlinkGoogle,
                      only: onlyGoogle,
                    ),
                  )
                : open?.google == true
                ? ApButton.outline(
                    label: trKey('uiSettingsMethodsLink'),
                    onPressed: onLinkGoogle,
                  )
                : null,
          ),
        if (apple)
          SettingRow(
            name: 'Apple',
            hint: trKey(
              user.appleLinked ? 'mobileLegacyLinked' : 'mobileLegacyNotLinked',
            ),
            trailing: ApButton.outline(
              label: trKey(
                user.appleLinked
                    ? 'uiSettingsMethodsUnlink'
                    : 'mobileLegacyLink',
              ),
              onPressed: user.appleLinked
                  ? () => _unlink(
                      context,
                      'Apple',
                      ApiClient.instance.appleUnlink,
                      only: open?.apple == true && feeds.methods == 1,
                      verifyIdentity: open?.apple == true,
                    )
                  : () => _linkApple(context),
            ),
          ),
        if (keys != null)
          for (final key in keys)
            SettingRow(
              name: key.deviceName,
              hint: key.createdOn.isEmpty
                  ? 'Passkey'
                  : 'Passkey・${trKey('uiSettingsPasskeyMade', {'day': dateWords(DateTime.parse(key.createdOn))})}',
              onTap: () => _openKey(context, key),
            ),
        if (keys != null && keys.isEmpty)
          SettingRow(
            name: trKey('uiSettingsPasskeyNone'),
            hint: trKey('uiSettingsPasskeyNoneHint'),
          ),
      ],
      foot: [
        if (keys == null && feeds.passkeys.error != null)
          UnreadNotice(
            trKey('uiSettingsPasskeyUnread'),
            onRetry: feeds.passkeys.load,
          )
        else if (keys == null)
          const SettingBones(),
        ApButton.outline(
          label: trKey('uiSettingsPasskeyAdd'),
          icon: ApIcons.plus,
          onPressed: onAddPasskey,
        ),
      ],
    );
  }

  void _openKey(BuildContext context, Passkey key) => openSheet<void>(
    context,
    (_) => _PasskeySheet(
      page: context,
      passkey: key,
      last: feeds.methods == 1,
      onChanged: _refresh,
    ),
  );
}

/// 一把 Passkey：改名與刪除。最後一種登入方式不能刪，伺服器也會拒絕。
class _PasskeySheet extends StatefulWidget {
  const _PasskeySheet({
    required this.page,
    required this.passkey,
    required this.last,
    required this.onChanged,
  });

  final BuildContext page;
  final Passkey passkey;
  final bool last;
  final VoidCallback onChanged;

  @override
  State<_PasskeySheet> createState() => _PasskeySheetState();
}

class _PasskeySheetState extends State<_PasskeySheet> {
  late final _name = TextEditingController(text: widget.passkey.deviceName);
  bool _missing = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final _PasskeySheet(:page, :passkey, :last, :onChanged) = widget;
    Navigator.pop(context);
    final done = await askAndRun(
      page,
      Confirmation(
        title: trKey('uiSettingsPasskeyDeleteTitle', {
          'name': passkey.deviceName,
        }),
        effects: [
          trKey('uiSettingsPasskeyEffectLogin'),
          trKey('uiSettingsPasskeyEffectDevices'),
          trKey('uiSettingsPasskeyEffectLocal'),
        ],
        blocked: last ? trKey('uiSettingsPasskeyLastBlocked') : null,
        action: trKey('uiSettingsPasskeyDelete'),
        run: () =>
            goneIsDone(() => ApiClient.instance.deletePasskey(passkey.id)),
        onUnsure: onChanged,
      ),
    );
    if (!done) return;
    onChanged();
    if (page.mounted) {
      apToast(
        page,
        trKey('uiSettingsPasskeyDeleted', {'name': passkey.deviceName}),
      );
    }
  }

  @override
  Widget build(BuildContext context) => EditSheet(
    page: widget.page,
    title: widget.passkey.deviceName,
    hint: trKey('uiSettingsPasskeySheetHint'),
    submitLabel: trKey('uiSettingsPasskeySave'),
    valid: () {
      setState(() => _missing = _name.text.trim().isEmpty);
      return !_missing;
    },
    save: () =>
        ApiClient.instance.renamePasskey(widget.passkey.id, _name.text.trim()),
    onUnsure: widget.onChanged,
    onSaved: () {
      widget.onChanged();
      if (widget.page.mounted) {
        apToast(widget.page, trKey('uiSettingsPasskeyRenamed'));
      }
    },
    foot: [
      ApButton.danger(
        label: trKey('uiSettingsPasskeyDelete'),
        large: true,
        onPressed: _delete,
      ),
    ],
    children: [
      ApField(
        label: trKey('uiSettingsPasskeyName'),
        controller: _name,
        helper: trKey('uiSettingsPasskeyNameHint'),
        error: _missing ? trKey('uiSettingsPasskeyNameNeeded') : null,
        onChanged: (_) {
          if (_missing) setState(() => _missing = false);
        },
      ),
    ],
  );
}
