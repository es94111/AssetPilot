import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/admin_service_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/edit_sheet.dart' show openSheet;
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import 'admin_attention.dart' show Json, adminRows;
import 'admin_parts.dart';
import 'email_section.dart' show mailReady;
import 'report_detail.dart';
import 'report_form.dart';
import 'report_words.dart';

/// 這一頁用到的三份資料，明細和新增的面板看同一份。
class ReportBook {
  final schedules = Feed(
    () async => adminRows(await ApiClient.instance.adminReportSchedules()),
  );
  final users = Feed(
    () async => adminRows(await ApiClient.instance.adminUsers()),
  );
  final email = Feed(ApiClient.instance.adminEmailProviders);

  Listenable get changes => Listenable.merge([schedules, users, email]);

  Future<void> load() => loadAll([schedules, users, email]);

  void dispose() {
    schedules.dispose();
    users.dispose();
    email.dispose();
  }

  Json? find(String id) =>
      schedules.data?.where((item) => item['id'] == id).firstOrNull;

  /// 確定沒有設定寄信才是 true，還沒讀到不算。
  bool get noMail => email.data != null && !mailReady(email.data!);

  /// 收件人的信箱。名單還沒讀到時是「…」，不能說成已經刪除。
  String who(Json item) {
    final users = this.users.data;
    if (users == null) return '…';
    final user = users
        .where((user) => user['id'] == item['userId'])
        .firstOrNull;
    return user == null ? trKey('uiAdminReportsGone') : userLabel(user);
  }

  /// 沒有信箱的帳號寫名稱。
  static String userLabel(Json user) => [
    user['email'],
    user['displayName'],
    user['id'],
  ].map((text) => '${text ?? ''}').firstWhere((text) => text.isNotEmpty);
}

/// 定期把收支報表寄給使用者。新增、暫停、馬上寄一次、刪除。
class ReportsSection extends StatefulWidget {
  const ReportsSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<ReportsSection> createState() => _ReportsSectionState();
}

class _ReportsSectionState extends State<ReportsSection> {
  final _book = ReportBook();
  int _shown = adminPage;

  @override
  void initState() {
    super.initState();
    unawaited(_book.load());
  }

  @override
  void dispose() {
    _book.dispose();
    super.dispose();
  }

  Future<void> _add() => openSheet<void>(
    context,
    (_) => ReportForm(
      page: context,
      book: _book,
      onSaved: () {
        if (!mounted) return;
        apToast(context, trKey('uiAdminReportsAdded'));
        unawaited(_book.schedules.load());
      },
    ),
  );

  Future<void> _open(Json item) => openSheet<void>(
    context,
    (_) => ReportDetail(
      page: context,
      book: _book,
      id: '${item['id']}',
      canWrite: widget.canWrite,
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _book.changes,
    builder: (context, _) => SectionPage(
      title: trKey('uiAdminSectionsReports'),
      about: trKey('uiAdminAboutReports'),
      canWrite: widget.canWrite,
      onRefresh: _book.load,
      children: [
        if (_book.noMail) SettingNotice(trKey('uiAdminReportsNoMail')),
        ...feedCards(_book.schedules, _list),
      ],
    ),
  );

  List<Widget> _list(List<Json> rows) {
    // 要先讀到使用者才選得了收件人。
    final add = widget.canWrite && _book.users.data != null ? _add : null;
    final unread = widget.canWrite && _book.users.error != null
        ? UnreadNotice(
            trKey('uiAppAdminReportUsers'),
            onRetry: _book.users.load,
          )
        : null;
    if (rows.isEmpty) {
      return [
        ?unread,
        ApCard(
          child: ApEmptyState(
            title: trKey('uiAdminReportsNone'),
            message: trKey('uiAdminReportsNoneHint'),
            actionLabel: add == null ? null : trKey('uiAdminReportsAdd'),
            onAction: add,
          ),
        ),
      ];
    }
    return [
      ?unread,
      SettingGroup(
        title: trKey('uiAdminReportsList'),
        hint: trKey('uiAdminReportsZoneNote'),
        action: widget.canWrite
            ? ApIconButton(
                icon: ApIcons.plus,
                label: trKey('uiAdminReportsAdd'),
                onPressed: add,
              )
            : null,
        rows: [for (final item in rows.take(_shown)) _row(item)],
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

  Widget _row(Json item) {
    final failed = reportFailed(item);
    return SettingRow(
      key: ValueKey('report-${item['id']}'),
      name: _book.who(item),
      hint: reportWhen(item),
      value: failed ? trKey('uiAdminReportsLastFailed') : reportState(item),
      valueNote: failed ? reportState(item) : null,
      warn: failed,
      onTap: () => _open(item),
    );
  }
}
