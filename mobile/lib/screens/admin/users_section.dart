import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart' show AddRefusal;
import '../settings/confirm_dialog.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../transfer/backup/backup_form.dart' show openOver;
import '../transfer/transfer_screen.dart';
import 'admin_attention.dart' show Json, adminMs, adminRows;
import 'admin_parts.dart';
import 'admin_words.dart';

const _rank = {'user': 0, 'readonly': 1, 'super': 2};

/// 使用者與權限。按一個人打開明細，改角色與刪除都在裡面，做之前還會再確認一次。
class UsersSection extends StatefulWidget {
  const UsersSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<UsersSection> createState() => _UsersSectionState();
}

class _UsersSectionState extends State<UsersSection> {
  final _api = ApiClient.instance;
  late final _feed = Feed(() async => adminRows(await _api.adminUsers()));

  /// 自己的識別碼。改到自己時要先說清楚。
  late final _me = Feed(() async => '${(await _api.me())['id'] ?? ''}');
  final _search = TextEditingController();
  bool _adminsOnly = false;
  int _shown = adminPage;

  /// 做完之後要管理員另外處理的事，例如照片沒刪乾淨。
  String _warning = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _feed.dispose();
    _me.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([_feed, _me]);

  static String _email(Json user) => '${user['email'] ?? ''}';
  static String _name(Json user) {
    final name = '${user['displayName'] ?? ''}';
    return name.isEmpty ? trKey('uiAdminUsersNoName') : name;
  }

  Future<void> _open(Json user) async {
    final role = adminRoleOf(user);
    final supers = _feed.data!.where((u) => adminRoleOf(u) == 'super').length;
    final picked = await apShowSheet<String>(
      context,
      title: _email(user).isEmpty ? _name(user) : _email(user),
      builder: (_) => _UserDetail(
        user: user,
        self: user['id'] == _me.data,
        canWrite: widget.canWrite,
        onlySuper: role == 'super' && supers <= 1,
      ),
    );
    if (picked == null || !mounted) return;
    await (picked == _deleteUser ? _delete(user) : _change(user, picked));
  }

  /// 伺服器說不行的原因是代號，換成說得懂的話。
  Future<T> _explain<T>(
    Future<T> Function() work, {
    required String lastAdmin,
    required String lastSuper,
  }) async {
    try {
      return await work();
    } on ApiException catch (error) {
      throw switch (error.code) {
        'last_admin_protected' => AddRefusal(lastAdmin),
        'last_super_admin_protected' => AddRefusal(lastSuper),
        _ => error,
      };
    }
  }

  Future<void> _change(Json user, String to) async {
    final from = adminRoleOf(user);
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('adminRoleChangeTitle'),
        name: _email(user),
        detail: trKey('uiAdminUsersRoleAsk', {
          'from': adminRoleName(from),
          'to': adminRoleName(to),
        }),
        effects: [
          adminRoleHint(to),
          if (user['id'] == _me.data) trKey('uiAdminUsersSelfRole'),
          if (_rank[to]! > _rank[from]!) trKey('uiAdminUsersRaise'),
        ],
        action: _toWords(to),
        danger: false,
        run: () => _explain(
          () => _api.adminUpdateUserRole('${user['id']}', {
            'isAdmin': to != 'user',
            'adminRole': to == 'readonly' ? 'readonly' : 'super',
          }),
          lastAdmin: trKey('adminRoleChangeLastAdmin'),
          lastSuper: trKey('adminRoleChangeLastSuperAdmin'),
        ),
        onUnsure: _feed.load,
      ),
    );
    if (!done) return;
    _done(user, trKey('uiAdminUsersChanged', {'email': _email(user)}));
  }

  Future<void> _delete(Json user) async {
    var warning = '';
    final self = user['id'] == _me.data;
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiAdminUsersRemoveAsk'),
        name: _email(user),
        detail: '${_name(user)}\n${trKey('uiPlanNoUndo')}',
        effects: [
          trKey('uiAdminUsersRemoveData'),
          trKey('uiAdminUsersRemoveAccess'),
          trKey('uiAdminUsersRemoveShared'),
          if (self) trKey('uiAdminUsersSelfRemove'),
        ],
        extra: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trKey('uiAdminUsersBackupFirst'), style: ApType.body),
            ApButton.text(
              label: trKey('uiAdminToTransfer'),
              onPressed: () => openOver<void>(context, const TransferScreen()),
            ),
          ],
        ),
        word: _email(user),
        wordLabel: trKey('uiAdminUsersTypeEmail'),
        keyboard: TextInputType.emailAddress,
        action: trKey('adminUserDeleteTitle'),
        run: () async {
          try {
            final reply = await _explain(
              () => _api.adminDeleteUser('${user['id']}'),
              lastAdmin: trKey('adminUserDeleteLastAdmin'),
              lastSuper: trKey('adminUserDeleteLastSuperAdmin'),
            );
            warning = '${reply['warning'] ?? ''}';
          } on ApiException catch (error) {
            // 沒收到回應後再按一次，人已經不在就是上一次刪好了。
            if (error.statusCode != 404) rethrow;
          }
        },
        onUnsure: _feed.load,
      ),
    );
    if (!done) return;
    _done(user, trKey('uiAdminUsersRemoved', {'email': _email(user)}));
    if (mounted) setState(() => _warning = warning);
  }

  void _done(Json user, String message) {
    if (!mounted) return;
    apToast(context, message);
    // 改到自己的權限時，這一頁能做的事可能已經不同，回到上一頁重新判斷。
    if (user['id'] == _me.data) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      return;
    }
    unawaited(_feed.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_feed, _me, _search]),
    builder: (context, _) {
      final word = _search.text.trim().toLowerCase();
      return SectionPage(
        title: trKey('uiAdminSectionsUsers'),
        about: trKey('uiAdminAboutUsers'),
        canWrite: widget.canWrite,
        onRefresh: _load,
        children: [
          if (_warning.isNotEmpty)
            SettingNotice(
              _warning,
              live: true,
              action: ApButton.outline(
                label: trKey('commonClose'),
                onPressed: () => setState(() => _warning = ''),
              ),
            ),
          ApSearchField(
            label: trKey('uiAdminUsersSearch'),
            controller: _search,
          ),
          ApSegmented<bool>(
            options: [
              (false, trKey('uiAdminUsersAll')),
              (true, trKey('uiAdminUsersAdmins')),
            ],
            value: _adminsOnly,
            onChanged: (value) => setState(() {
              _adminsOnly = value;
              _shown = adminPage;
            }),
          ),
          ...feedCards(_feed, (all) {
            final rows = [
              for (final user in all)
                if ((!_adminsOnly || adminRoleOf(user) != 'user') &&
                    '${_email(user)} ${user['displayName'] ?? ''}'
                        .toLowerCase()
                        .contains(word))
                  user,
            ];
            return _list(rows);
          }),
        ],
      );
    },
  );

  List<Widget> _list(List<Json> rows) {
    if (rows.isEmpty) {
      return [
        ApCard(
          child: ApEmptyState(
            title: trKey('uiAdminUsersNone'),
            actionLabel: trKey('uiAdminRecordsClear'),
            onAction: () {
              _search.clear();
              setState(() => _adminsOnly = false);
            },
          ),
        ),
      ];
    }
    return [
      SettingGroup(
        title: trKey('uiAdminUsersCount', {'count': rows.length}),
        rows: [
          for (final user in rows.take(_shown))
            SettingRow(
              key: ValueKey('user-${user['id']}'),
              name: _email(user).isEmpty ? _name(user) : _email(user),
              hint: _email(user).isEmpty ? null : _name(user),
              value: adminRoleOf(user) == 'user'
                  ? null
                  : adminRoleName(adminRoleOf(user)),
              onTap: () => _open(user),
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
  }
}

const _deleteUser = 'delete';

String _toWords(String role) => switch (role) {
  'super' => trKey('uiAdminUsersToSuper'),
  'readonly' => trKey('uiAdminUsersToReadonly'),
  _ => trKey('uiAdminUsersToUser'),
};

/// 一個人的明細。選了要做的事就關掉面板並回傳：新的角色，或 [_deleteUser]。
class _UserDetail extends StatelessWidget {
  const _UserDetail({
    required this.user,
    required this.self,
    required this.canWrite,
    required this.onlySuper,
  });

  final Json user;
  final bool self, canWrite, onlySuper;

  @override
  Widget build(BuildContext context) {
    final role = adminRoleOf(user);
    final googleLinked = '${user['googleId'] ?? ''}'.isNotEmpty;
    final appleStatus = switch (user['appleLinked']) {
      true => trKey('uiAdminUsersLinked'),
      false => trKey('uiAdminUsersNotLinked'),
      _ => '—',
    };
    final quiet = ApType.body.copyWith(color: context.ap.text2);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (self) Text(trKey('uiAdminUsersSelf'), style: quiet),
          ValueList([
            (trKey('uiAdminUsersName'), _UsersSectionState._name(user)),
            (trKey('uiAdminUsersRole'), adminRoleName(role)),
            (
              trKey('uiAdminUsersGoogle'),
              trKey(
                googleLinked ? 'uiAdminUsersLinked' : 'uiAdminUsersNotLinked',
              ),
            ),
            (trKey('uiAdminUsersApple'), appleStatus),
            (
              trKey('uiAdminUsersJoined'),
              dateOnlyWords(adminMs(user['createdAt'])),
            ),
          ]),
          Text(adminRoleHint(role), style: quiet),
          if (canWrite && onlySuper)
            SettingNotice(trKey('uiAdminUsersOnlySuper'), kind: NoticeKind.info)
          else if (canWrite) ...[
            Semantics(
              header: true,
              child: Text(
                trKey('uiAdminUsersChangeRole'),
                style: ApType.section,
              ),
            ),
            for (final option in _rank.keys)
              if (option != role)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ApButton.outline(
                      label: _toWords(option),
                      onPressed: () => Navigator.pop(context, option),
                    ),
                    Text(
                      adminRoleHint(option),
                      style: ApType.sub.copyWith(color: context.ap.text2),
                    ),
                  ],
                ),
            Divider(height: 1, color: context.ap.line),
            Text(trKey('uiAdminUsersRemoveHint'), style: quiet),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ApButton.danger(
                label: trKey('uiAdminUsersRemove'),
                onPressed: () => Navigator.pop(context, _deleteUser),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
