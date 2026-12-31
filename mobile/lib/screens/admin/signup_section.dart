import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/confirm_dialog.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart' show Json, adminMs, adminRows;
import 'admin_parts.dart';
import 'signup_rules.dart';

/// 誰可以註冊、管理員可以從哪裡進來。
class SignupSection extends StatefulWidget {
  const SignupSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<SignupSection> createState() => _SignupSectionState();
}

class _SignupSectionState extends State<SignupSection> {
  final _settings = SystemSettings();

  /// 自己以管理員身分登入的紀錄，用來判斷存了名單會不會把自己擋在外面。
  final _mine = Feed(
    () async =>
        adminRows(
          (await ApiClient.instance.adminStatus('login-audit?scope=admin-self')
              as Map)['logs'],
        ).firstOrNull ??
        const <String, dynamic>{},
  );
  final _emails = TextEditingController();
  final _ips = TextEditingController();

  /// 還沒存的修改。兩張卡各存各的。
  bool? _open;
  bool _emailsTyped = false, _ipsTyped = false;
  List<String> _badEmails = const [], _badIps = const [];

  /// 正在存的是下面那張卡。
  bool _savingIps = false;

  @override
  void initState() {
    super.initState();
    _settings.feed.addListener(_fill);
    unawaited(_load());
  }

  @override
  void dispose() {
    _settings.dispose();
    _mine.dispose();
    _emails.dispose();
    _ips.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([_settings.feed, if (widget.canWrite) _mine]);

  static List<String> _list(Object? value) => [
    for (final item in value as List? ?? const []) '$item',
  ];

  /// 沒有動過的欄位跟著伺服器的內容。
  void _fill() {
    final now = _settings.feed.data;
    if (now == null) return;
    if (!_emailsTyped) {
      _emails.text = _list(now['allowedRegistrationEmails']).join('\n');
    }
    if (!_ipsTyped) _ips.text = _list(now['adminIpAllowlist']).join('\n');
  }

  bool get _dirty => _open != null || _emailsTyped;

  Future<void> _saveRules() async {
    final list = parseList(_emails.text);
    setState(() {
      _badEmails = _emailsTyped ? wrongEmails(list) : const [];
      _savingIps = false;
    });
    if (_badEmails.isNotEmpty) return;
    final done = await _settings.save(context, {
      'publicRegistration': ?_open,
      if (_emailsTyped) 'allowedRegistrationEmails': list,
    });
    if (done && mounted) _resetRules();
  }

  void _resetRules() => setState(() {
    _open = null;
    _emailsTyped = false;
    _badEmails = const [];
    _settings.act.clear();
    _fill();
  });

  Future<void> _saveIps() async {
    final list = parseList(_ips.text);
    setState(() {
      _badIps = wrongIps(list);
      _savingIps = true;
    });
    if (_badIps.isNotEmpty) return;
    final mine = '${_mine.data?['ipAddress'] ?? ''}';
    if (locksOut(list, mine)) {
      // 失敗的原因寫在視窗裡，所以直接在裡面送出。
      final done = await askAndRun(
        context,
        Confirmation(
          title: trKey('uiAdminSignupLockTitle'),
          name: trKey('uiAdminSignupLockHint'),
          detail: list.join('\n'),
          effects: [
            trKey('uiAdminSignupLockAll'),
            mine.isEmpty
                ? trKey('uiAdminSignupLockUnknown')
                : trKey('uiAdminSignupLockYou', {'ip': mine}),
            trKey('uiAdminSignupLockFix'),
          ],
          action: trKey('uiAdminSignupLockGo'),
          run: () async {
            final reply = await ApiClient.instance.updateAdminSystemSettings({
              'adminIpAllowlist': list,
            });
            _settings.feed.put({
              ..._settings.feed.data!,
              'adminIpAllowlist': reply['adminIpAllowlist'] ?? list,
            });
          },
          onUnsure: _settings.feed.load,
        ),
      );
      if (!done || !mounted) return;
      apToast(context, trKey('uiAdminActSaved'));
      return _resetIps();
    }
    final done = await _settings.save(context, {'adminIpAllowlist': list});
    if (done && mounted) _resetIps();
  }

  void _resetIps() => setState(() {
    _ipsTyped = false;
    _badIps = const [];
    _settings.act.clear();
    _fill();
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_settings.changes, _mine]),
    builder: (context, _) => SectionPage(
      title: trKey('uiAdminSectionsSignup'),
      about: trKey('uiAdminAboutSignup'),
      canWrite: widget.canWrite,
      onRefresh: _load,
      dirty: _dirty || _ipsTyped,
      busy: _settings.act.busy,
      children: feedCards(
        _settings.feed,
        (data) => [_rules(data), _addresses(data)],
      ),
    ),
  );

  Widget _rules(Json data) {
    final open = data['publicRegistration'] == true;
    final list = _list(data['allowedRegistrationEmails']);
    final busy = _settings.act.busy;
    // 有限制時，也要說收到帳本邀請的人是例外。舊的伺服器沒有這一項，就不說。
    final rule = list.isEmpty && open
        ? trKey('uiAdminSignupNowOpen')
        : [
            list.isEmpty
                ? trKey('uiAdminSignupNowClosed')
                : trKey('uiAdminSignupNowList', {'count': list.length}),
            switch (data['invitedRegistration']) {
              'admin' => trKey('uiAdminSignupInvitedAdmin'),
              'member' => trKey('uiAdminSignupInvitedMember'),
              _ => '',
            },
          ].join();
    return SettingGroup(
      title: trKey('uiAdminSignupTitle'),
      hint: trKey('uiAdminSignupHint'),
      foot: [
        SettingNotice(
          '${trKey('uiAdminSignupNow')}：$rule',
          kind: open && list.isEmpty ? NoticeKind.warn : NoticeKind.info,
        ),
        if (!widget.canWrite)
          ValueList([
            (
              trKey('uiAdminSignupOpen'),
              trKey(open ? 'uiAdminOn' : 'uiAdminOff'),
            ),
            (
              trKey('uiAdminSignupEmails'),
              list.isEmpty ? trKey('uiAdminSignupNoList') : list.join('\n'),
            ),
          ])
        else ...[
          CheckRow(
            title: trKey('uiAdminSignupOpen'),
            hint: trKey('uiAdminSignupOpenHint'),
            value: _open ?? open,
            onChanged: busy ? null : (on) => setState(() => _open = on),
          ),
          ApField(
            label: trKey('uiAdminSignupEmails'),
            controller: _emails,
            enabled: !busy,
            maxLines: 4,
            keyboardType: TextInputType.multiline,
            helper: trKey('uiAdminSignupEmailsHint'),
            error: _badEmails.isEmpty
                ? null
                : trKey('uiAdminSignupWrongEmails', {
                    'items': _badEmails.take(3).join('、'),
                  }),
            onChanged: (_) => setState(() {
              _emailsTyped = true;
              _badEmails = const [];
            }),
          ),
          SaveRow(
            act: _settings.act,
            dirty: _dirty,
            mine: !_savingIps,
            onSave: _saveRules,
            onReset: _resetRules,
          ),
        ],
      ],
    );
  }

  Widget _addresses(Json data) {
    final list = _list(data['adminIpAllowlist']);
    final busy = _settings.act.busy;
    final mine = _mine.data;
    return SettingGroup(
      title: trKey('uiAdminSignupIpTitle'),
      hint: trKey('uiAdminSignupIpHint'),
      foot: [
        if (!widget.canWrite)
          ValueList([
            (
              trKey('uiAdminSignupIps'),
              list.isEmpty ? trKey('uiAdminSignupNoIps') : list.join('\n'),
            ),
          ])
        else ...[
          if (mine != null && mine.isNotEmpty)
            SettingNotice(
              trKey('uiAdminSignupYourIp', {
                'ip': mine['ipAddress'],
                'time': whenWords(adminMs(mine['loginAt'])),
              }),
              kind: NoticeKind.info,
            ),
          ApField(
            label: trKey('uiAdminSignupIps'),
            controller: _ips,
            enabled: !busy,
            maxLines: 3,
            keyboardType: TextInputType.multiline,
            helper: trKey('uiAdminSignupIpsHint'),
            error: _badIps.isEmpty
                ? null
                : trKey('uiAdminSignupWrongIps', {
                    'items': _badIps.take(3).join('、'),
                  }),
            onChanged: (_) => setState(() {
              _ipsTyped = true;
              _badIps = const [];
            }),
          ),
          SaveRow(
            act: _settings.act,
            dirty: _ipsTyped,
            mine: _savingIps,
            onSave: _saveIps,
            onReset: _resetIps,
          ),
        ],
      ],
    );
  }
}
