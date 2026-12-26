import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/admin_security_api.dart';
import '../../api_client.dart';
import '../../format.dart' show intFmt;
import '../../l10n.dart';
import '../../platform/exchange_folder.dart';
import '../../platform/file_exchange.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart' show AddRefusal;
import '../plan/plan_save.dart' show planUncertain;
import '../plan/plan_widgets.dart' show PlanFailed;
import '../settings/settings_act.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart' show Json, adminMs, adminRows;
import 'admin_parts.dart';
import 'audit_details.dart';
import 'audit_retention.dart';
import 'audit_rows.dart';
import 'record_filters.dart';
import 'records.dart';
import 'security_parts.dart';

/// 讀到的一頁，記著是用什麼條件讀的，換條件時才不會把舊的當成新的。
typedef _Page = ({AuditFilter filter, int page, Json data});

/// 誰在什麼時候改了什麼。先列紀錄，保留多久與清除放在後面。
class AuditSection extends StatefulWidget {
  const AuditSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<AuditSection> createState() => _AuditSectionState();
}

class _AuditSectionState extends State<AuditSection> {
  final _api = ApiClient.instance;
  AuditFilter _filter = const AuditFilter();
  int _page = 1;

  late final _users = Feed(() async => adminRows(await _api.adminUsers()));
  late final _list = Feed<_Page>(_read);
  late final _retention = Retention();
  final _export = Act();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _users.dispose();
    _list.dispose();
    _retention.dispose();
    _export.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([_list, _users, _retention.days]);

  Future<_Page> _read() async {
    final filter = _filter, page = _page;
    final data = await _api.adminAudit({
      ...filter.params,
      'page': '$page',
      'pageSize': '$adminPage',
    });
    final last = _pages(data);
    // 清除之後頁數變少，這一頁可能已經沒有了，改看最後一頁。
    if (page > last && identical(filter, _filter) && page == _page) {
      _page = last;
      return _read();
    }
    return (filter: filter, page: page, data: data);
  }

  static int _pages(Json data) => (data['totalPages'] as num).toInt();
  static int _total(Json data) => (data['total'] as num).toInt();

  bool get _fresh =>
      identical(_list.data?.filter, _filter) && _list.data?.page == _page;

  void _change(AuditFilter next) {
    setState(() {
      _filter = next;
      _page = 1;
    });
    _export.clear();
    unawaited(_list.load());
  }

  void _turn(BuildContext context, int to) {
    setState(() => _page = to);
    unawaited(_list.load());
    Scrollable.of(context).position.jumpTo(0);
  }

  Future<void> _saveCsv() async {
    var saved = false;
    final params = _filter.params;
    final done = await _export.run(() async {
      final DownloadedFile file;
      try {
        file = await _api.adminExportAudit(params);
      } catch (error) {
        // 讀取沒有「不確定有沒有做完」，確定的原因才照伺服器說的。
        if (planUncertain(error)) throw AddRefusal(exportFailed);
        rethrow;
      }
      // 收到的不是 CSV，多半是公共 Wi-Fi 的登入頁，不能存成紀錄。
      if (!file.mime.startsWith('text/csv')) {
        await ExchangeFolder.remove(file.file);
        throw AddRefusal(exportFailed);
      }
      if (!mounted) {
        return ExchangeFolder.remove(file.file);
      }
      saved = await FileExchange.instance.save(
        file.file,
        name: file.name,
        mime: file.mime,
      );
    });
    if (done && saved && mounted) {
      apToast(context, trKey('uiAdminAuditExported'));
    }
  }

  List<Widget> _fields(AuditFilter value, ValueChanged<AuditFilter> onChanged) {
    AuditFilter next({String? user, String? group, String? result}) =>
        AuditFilter(
          user: user ?? value.user,
          group: group ?? value.group,
          result: result ?? value.result,
          from: value.from,
          to: value.to,
        );
    return [
      ApSelect<String>(
        label: trKey('uiAdminAuditKind'),
        value: value.group,
        options: [
          ApOption('', trKey('uiAdminAuditAnyKind')),
          for (final id in auditGroups.keys) ApOption(id, auditGroupName(id)),
        ],
        onChanged: (group) => onChanged(next(group: group)),
      ),
      ApSelect<String>(
        label: trKey('uiAdminAuditWho'),
        value: value.user,
        options: [
          ApOption('', trKey('uiAdminLoginsEveryone')),
          for (final user in _users.data ?? const <Json>[])
            ApOption('${user['id']}', '${user['email']}'),
        ],
        onChanged: (user) => onChanged(next(user: user)),
      ),
      ApSelect<String>(
        label: trKey('uiAdminLoginsResult'),
        value: value.result,
        options: [
          ApOption('', trKey('uiAdminRecordsAnyResult')),
          for (final id in auditResults) ApOption(id, auditResultName(id)),
        ],
        onChanged: (result) => onChanged(next(result: result)),
      ),
      ...dateFields(
        value.from,
        value.to,
        (from, to) => onChanged(
          AuditFilter(
            user: value.user,
            group: value.group,
            result: value.result,
            from: from,
            to: to,
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_users, _list, _export, _retention.changes]),
    builder: (context, _) {
      final fresh = _fresh;
      // 換了條件卻讀不到時，舊的內容不符合新的條件，不能留著。
      final data = fresh || _list.error == null ? _list.data?.data : null;
      final rows = adminRows(data?['data']);
      final total = data == null ? 0 : _total(data);
      return RecordsPage(
        title: trKey('uiAdminSectionsAudit'),
        about: trKey('uiAdminAboutAudit'),
        canWrite: widget.canWrite,
        onRefresh: _load,
        dirty: _retention.dirty,
        busy: _retention.act.busy,
        top: (wide) => [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!wide)
                FilterButton<AuditFilter>(
                  value: _filter,
                  none: const AuditFilter(),
                  countOf: (filter) => filter.count,
                  fields: _fields,
                  onChanged: _change,
                ),
              if (data != null)
                FoundLine(
                  text: fresh
                      ? trKey('uiAdminRecordsFound', {'count': intFmt(total)})
                      : trKey('commonLoading'),
                  onClear: _filter.count == 0
                      ? null
                      : () => _change(const AuditFilter()),
                ),
            ],
          ),
          if (_export.problem case final problem?) ProblemNotice(problem),
          if (data == null && _list.error != null)
            PlanFailed(error: _list.error, onRetry: _list.load)
          else
            ...feedCards(
              _list,
              (_) => [
                if (rows.isEmpty)
                  ApCard(
                    child: ApEmptyState(
                      title: trKey('uiAdminAuditNone'),
                      actionLabel: _filter.count > 0
                          ? trKey('uiAdminRecordsClear')
                          : null,
                      onAction: _filter.count > 0
                          ? () => _change(const AuditFilter())
                          : null,
                    ),
                  ),
              ],
            ),
        ],
        count: rows.length,
        dim: !fresh,
        row: (index) => _row(rows[index]),
        bottom: [
          if (total > 0)
            Builder(builder: (context) => _pager(context, fresh, total, data!)),
        ],
        side: (wide) => [
          if (wide) FilterCard(fields: _fields(_filter, _change)),
          RetentionCard(
            key: const ValueKey('retention'),
            _retention,
            canWrite: widget.canWrite,
            onPurged: _list.load,
          ),
        ],
      );
    },
  );

  Widget _row(Json log) => RecordRow(
    key: ValueKey('audit-${log['id']}'),
    title: auditActionName(log),
    time: whenWords(adminMs(log['timestamp'])),
    alert: log['result'] == 'success' ? '' : auditResultName(log['result']),
    // 伺服器有兩種寫法，都是失敗。
    danger: const ['failed', 'failure'].contains(log['result']),
    detail: _who(log),
    onTap: () => showAuditLog(context, log, _who(log)),
  );

  /// 使用者名單還沒讀到時不能說他已經刪除。
  String _who(Json log) {
    final id = '${log['user_id'] ?? ''}';
    // 自動輪替金鑰時，伺服器寫的使用者是 system。
    if (id.isEmpty || id == 'system') return trKey('uiAdminAuditSystem');
    final users = _users.data;
    if (users == null) return _users.error == null ? '…' : id;
    final email =
        users.where((user) => user['id'] == id).firstOrNull?['email'] ?? '';
    return '$email'.isEmpty ? trKey('uiAdminAuditGone') : '$email';
  }

  Widget _pager(BuildContext context, bool fresh, int total, Json data) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [
      if (total > adminPage)
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: trKey('uiAdminAuditPages'),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ApIconButton(
                icon: ApIcons.chevronLeft,
                label: trKey('uiAdminAuditNewer'),
                onPressed: _page <= 1 ? null : () => _turn(context, _page - 1),
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  trKey('uiAdminAuditPage', {
                    'page': _page,
                    'pages': _pages(data),
                  }),
                  style: ApType.body,
                ),
              ),
              ApIconButton(
                icon: ApIcons.chevronRight,
                label: trKey('uiAdminAuditOlder'),
                onPressed: _page >= _pages(data)
                    ? null
                    : () => _turn(context, _page + 1),
              ),
            ],
          ),
        ),
      if (widget.canWrite)
        ApButton.text(
          label: _filter.count > 0
              ? trKey('uiAdminAuditExportSome', {'count': intFmt(total)})
              : trKey('uiAdminAuditExportAll', {'count': intFmt(total)}),
          icon: ApIcons.download,
          busy: _export.busy,
          onPressed: fresh ? _saveCsv : null,
        ),
    ],
  );
}
