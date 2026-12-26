import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/admin_security_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_save.dart' show planUncertain;
import '../settings/confirm_dialog.dart';
import '../settings/settings_act.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart' show Json, adminMs, adminRows;
import 'admin_parts.dart';
import 'admin_words.dart';
import 'login_rows.dart';
import 'record_filters.dart';
import 'records.dart';
import 'security_parts.dart';

/// 伺服器一次最多給 500 筆、刪 500 筆。
const _serverLimit = 500;

/// 所有人的登入與失敗，或自己以管理員身分登入的紀錄。
class LoginsSection extends StatefulWidget {
  const LoginsSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<LoginsSection> createState() => _LoginsSectionState();
}

class _LoginsSectionState extends State<LoginsSection> {
  final _api = ApiClient.instance;
  late final _all = Feed(() async => adminRows(await _api.adminLogins()));
  late final _own = Feed(
    () async => adminRows(await _api.adminLogins(mine: true)),
  );
  final _export = Act();
  bool _mine = false;
  LoginFilter _filter = const LoginFilter();
  int _shown = adminPage;

  /// 正在選取，以及選了哪些。條件一變就清掉。
  bool _picking = false;
  Set<String> _picked = const {};

  Feed<List<Json>> get _feed => _mine ? _own : _all;
  bool get _canPick => widget.canWrite && !_mine;

  @override
  void initState() {
    super.initState();
    unawaited(_all.load());
  }

  @override
  void dispose() {
    _all.dispose();
    _own.dispose();
    _export.dispose();
    super.dispose();
  }

  static String _id(Json log) => '${log['id'] ?? ''}';

  static String _who(Json log) {
    final email = '${log['email'] ?? ''}';
    return email.isEmpty ? trKey('uiAdminLoginsNobody') : email;
  }

  static String _how(Json log) =>
      adminMethodWords('${log['loginMethod'] ?? ''}');

  static String _place(Json log) {
    final code = '${log['country'] ?? ''}';
    return code == 'LOCAL'
        ? trKey('uiSettingsLoginsLocal')
        : countryWords(code);
  }

  static String _reason(Json log) =>
      loginFailed(log) ? loginReasonWords('${log['failureReason'] ?? ''}') : '';

  static String _result(Json log) =>
      trKey(loginFailed(log) ? 'uiAdminLoginsFailed' : 'uiAdminLoginsOk');

  void _stopPicking() => setState(() {
    _picking = false;
    _picked = const {};
  });

  void _change(LoginFilter next) => setState(() {
    _filter = next;
    _shown = adminPage;
    _picking = false;
    _picked = const {};
  });

  void _switch(bool mine) {
    // 換一種紀錄就重新開始，選取與篩選都不能留著。
    _change(const LoginFilter());
    setState(() => _mine = mine);
    if (_feed.data == null) unawaited(_feed.load());
  }

  void _toggle(Json log) => setState(() {
    _picking = true;
    final id = _id(log);
    _picked = _picked.contains(id)
        ? ({..._picked}..remove(id))
        : {..._picked, id};
  });

  Future<void> _saveCsv(List<Json> rows) async {
    var saved = false;
    final done = await _export.run(() async {
      saved = await saveText(
        '\ufeff${loginsCsv(rows, exactWords)}',
        name: 'login-audit-${DateTime.now().millisecondsSinceEpoch}.csv',
        mime: 'text/csv',
      );
    }, unsure: exportFailed);
    if (done && saved && mounted) {
      apToast(context, trKey('uiAppAdminLoginsExported'));
    }
  }

  Future<void> _delete(List<Json> logs) async {
    final ids = logs.map(_id).toList();
    var unsure = false, deleted = 0;
    final one = logs.length == 1 ? logs.single : null;
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiAdminLoginsDeleteAsk', {'count': ids.length}),
        name: one == null ? trKey('uiPlanNoUndo') : _who(one),
        detail: one == null
            ? null
            : '${exactWords(adminMs(one['loginAt']))}・${one['ipAddress']}\n'
                  '${trKey('uiPlanNoUndo')}',
        effects: [
          trKey('uiAdminLoginsDeleteTrace'),
          trKey('uiAdminLoginsDeleteKeep'),
        ],
        action: trKey('uiAdminLoginsDeleteGo', {'count': ids.length}),
        run: () async {
          try {
            deleted = await withIdentity(
              context,
              () => _api.adminDeleteLogins(ids),
            );
          } on ApiException catch (error) {
            // 上一次沒收到回應，這次說不在了，就是上一次刪好的。
            if (!unsure || error.statusCode != 404 || error.serverOld) {
              unsure = unsure || planUncertain(error);
              rethrow;
            }
          } catch (_) {
            unsure = true;
            rethrow;
          }
          if (unsure) deleted = ids.length;
        },
        unsure: trKey('uiAdminActUnsure'),
        onUnsure: _all.load,
      ),
    );
    if (!done || !mounted) return;
    _stopPicking();
    apToast(context, trKey('uiAdminLoginsDeleted', {'count': deleted}));
    unawaited(_all.load());
  }

  Future<void> _open(Json log) async {
    String or(Object? value) => '${value ?? ''}'.isEmpty ? '—' : '$value';
    final mine = _mine;
    final reason = _reason(log);
    final delete = await apShowSheet<bool>(
      context,
      title: mine ? _how(log) : _who(log),
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            ValueList([
              (trKey('uiAdminLoginsTime'), exactWords(adminMs(log['loginAt']))),
              if (!mine) ...[
                (
                  trKey('uiAdminLoginsResult'),
                  [_result(log), if (reason.isNotEmpty) reason].join('・'),
                ),
                (trKey('uiAdminUsersName'), or(log['displayName'])),
              ],
              (trKey('uiAdminLoginsHow'), _how(log)),
              (trKey('uiAdminLoginsIp'), or(log['ipAddress'])),
              (trKey('uiAdminLoginsPlace'), or(_place(log))),
              (trKey('uiAdminLoginsDevice'), or(log['device'])),
              (trKey('uiAdminLoginsAgent'), or(log['userAgent'])),
            ]),
            if (_canPick && canDeleteLogin(log))
              ApButton.danger(
                label: trKey('uiAdminLoginsDeleteOne'),
                icon: ApIcons.trash2,
                onPressed: () => Navigator.pop(context, true),
              ),
          ],
        ),
      ),
    );
    if (delete == true && mounted) await _delete([log]);
  }

  List<Widget> _fields(LoginFilter value, ValueChanged<LoginFilter> onChanged) {
    LoginFilter next({String? email, bool? failed}) => LoginFilter(
      email: email ?? value.email,
      failed: failed ?? value.failed,
      from: value.from,
      to: value.to,
    );
    return [
      ApSelect<String>(
        label: trKey('uiAdminLoginsPerson'),
        value: value.email,
        options: [
          ApOption('', trKey('uiAdminLoginsEveryone')),
          for (final (email, label) in loginPeople(_all.data ?? const []))
            ApOption(email, label),
        ],
        onChanged: (email) => onChanged(next(email: email)),
      ),
      ApSelect<bool>(
        label: trKey('uiAdminLoginsResult'),
        value: value.failed,
        options: [
          ApOption(false, trKey('uiAdminRecordsAnyResult')),
          ApOption(true, trKey('uiAdminLoginsOnlyFailed')),
        ],
        onChanged: (failed) => onChanged(next(failed: failed)),
      ),
      ...dateFields(
        value.from,
        value.to,
        (from, to) => onChanged(
          LoginFilter(
            email: value.email,
            failed: value.failed,
            from: from,
            to: to,
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_all, _own, _export]),
    builder: (context, _) {
      final feed = _feed;
      final rows = [
        for (final log in feed.data ?? const <Json>[])
          if (_mine || _filter.keeps(log)) log,
      ];
      final shown = rows.take(_shown).toList();
      final able = shown.where(canDeleteLogin).toList();
      // 只算還在、而且符合條件的，確認視窗寫幾筆就刪幾筆。
      final chosen = [
        for (final log in rows)
          if (_picked.contains(_id(log))) log,
      ];
      return RecordsPage(
        title: trKey('uiAdminSectionsLogins'),
        about: trKey('uiAdminAboutLogins'),
        onRefresh: feed.load,
        onBack: _picking ? _stopPicking : null,
        top: (wide) => [
          ApSegmented<bool>(
            options: [
              (false, trKey('uiAdminLoginsEveryone')),
              (true, trKey('uiAdminLoginsMine')),
            ],
            value: _mine,
            onChanged: _switch,
          ),
          if (!_mine) _tools(wide, rows, able),
          if (_export.problem case final problem?) ProblemNotice(problem),
          ...feedCards(
            feed,
            (_) => [
              if (rows.isEmpty)
                ApCard(
                  child: ApEmptyState(
                    title: trKey('uiAdminLoginsNone'),
                    actionLabel: !_mine && _filter.count > 0
                        ? trKey('uiAdminRecordsClear')
                        : null,
                    onAction: !_mine && _filter.count > 0
                        ? () => _change(const LoginFilter())
                        : null,
                  ),
                ),
            ],
          ),
        ],
        count: shown.length,
        row: (index) => _row(shown[index]),
        bottom: [
          if (rows.length > adminPage)
            _More(
              shown: shown.length,
              total: rows.length,
              onMore: () => setState(() => _shown += adminPage),
            ),
          if (!_mine && (feed.data?.length ?? 0) >= _serverLimit)
            Text(
              trKey('uiAdminLoginsLimit', {'count': _serverLimit}),
              style: ApType.sub.copyWith(color: context.ap.text2),
            ),
        ],
        side: (wide) => [
          if (wide && !_mine) FilterCard(fields: _fields(_filter, _change)),
        ],
        bar: _picking ? _bar(able, chosen) : null,
      );
    },
  );

  Widget _tools(bool wide, List<Json> rows, List<Json> able) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      Wrap(
        spacing: 8,
        children: [
          if (!wide)
            FilterButton<LoginFilter>(
              value: _filter,
              none: const LoginFilter(),
              countOf: (filter) => filter.count,
              fields: _fields,
              onChanged: _change,
            ),
          if (widget.canWrite) ...[
            ApButton.outline(
              label: trKey('uiAdminRecordsExport'),
              icon: ApIcons.download,
              busy: _export.busy,
              onPressed: rows.isEmpty ? null : () => _saveCsv(rows),
            ),
            if (!_picking)
              ApButton.outline(
                label: trKey('uiTxSelect'),
                icon: ApIcons.listChecks,
                onPressed: able.isEmpty
                    ? null
                    : () => setState(() => _picking = true),
              ),
          ],
        ],
      ),
      if (_all.data != null)
        FoundLine(
          text: trKey('uiAdminRecordsFound', {'count': rows.length}),
          onClear: _filter.count == 0
              ? null
              : () => _change(const LoginFilter()),
        ),
    ],
  );

  Widget _row(Json log) {
    final deletable = canDeleteLogin(log);
    final reason = _reason(log);
    final picks = _picking && deletable;
    return RecordRow(
      key: ValueKey('login-${_id(log)}'),
      title: _mine ? _how(log) : _who(log),
      time: whenWords(adminMs(log['loginAt'])),
      alert: loginFailed(log) ? (reason.isEmpty ? _result(log) : reason) : '',
      detail: [
        if (!_mine) _how(log),
        '${log['ipAddress'] ?? ''}',
        _place(log),
      ].where((text) => text.isNotEmpty).join('・'),
      picked: picks ? _picked.contains(_id(log)) : null,
      onTap: () => picks ? _toggle(log) : _open(log),
      onLongPress: _canPick && deletable ? () => _toggle(log) : null,
    );
  }

  /// 選取時固定在下面：選了幾筆、選取看得到的、取消、刪除。
  Widget _bar(List<Json> able, List<Json> chosen) {
    final everything = able.every((log) => _picked.contains(_id(log)));
    Widget line(List<Widget> children) => Wrap(
      alignment: children.length == 1
          ? WrapAlignment.end
          : WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: children,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line([
          Semantics(
            liveRegion: true,
            child: Text(
              trKey('uiAdminRecordsPicked', {'count': chosen.length}),
              style: ApType.row.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          ApButton.text(
            label: trKey('uiAdminRecordsUnpick'),
            onPressed: _stopPicking,
          ),
        ]),
        line([
          if (!everything)
            Transform.translate(
              // 按鈕左邊有留白，往左移才和上面的字對齊。
              offset: const Offset(-12, 0),
              child: ApButton.text(
                label: trKey('uiAdminRecordsPickShown', {'count': able.length}),
                onPressed: () =>
                    setState(() => _picked = {..._picked, ...able.map(_id)}),
              ),
            ),
          ApButton.danger(
            label: trKey('uiPlanDelete'),
            icon: ApIcons.trash2,
            onPressed: chosen.isEmpty ? null : () => _delete(chosen),
          ),
        ]),
      ],
    );
  }
}

/// 清單下面：現在看到幾筆，按了再多看一些。
class _More extends StatelessWidget {
  const _More({required this.shown, required this.total, required this.onMore});

  final int shown, total;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [
      Text(
        trKey('uiAdminRecordsRecordsShown', {'shown': shown, 'total': total}),
        style: ApType.sub.copyWith(color: context.ap.text2),
      ),
      if (shown < total)
        ApButton.outline(
          label: trKey('uiAdminRecordsMore', {
            'count': (total - shown).clamp(0, adminPage),
          }),
          onPressed: onMore,
        ),
    ],
  );
}
