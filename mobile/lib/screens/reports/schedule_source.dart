import '../../api_client.dart';
import '../../models.dart';
import '../ledger_screen.dart' show LedgerOption;
import '../plan/plan_save.dart';
import '../plan/plan_source.dart';

/// 定期寄送頁的內容。
class ScheduleBook {
  const ScheduleBook(this.schedules, this.ledgers, this.user);

  final List<ReportSchedule> schedules;
  final List<LedgerOption> ledgers;

  /// 收件人就是自己。讀不到時是 null，頁面仍然能用。
  final AppUser? user;

  /// 只能查看的管理員，伺服器不讓寄。
  bool get canTest => user?.isSuperAdmin ?? false;

  LedgerOption? ledger(String id) =>
      ledgers.where((ledger) => ledger.id == id).firstOrNull;

  /// 可以寄的帳本。只能查看的帳本，伺服器不寄。
  List<LedgerOption> get sendable => [
    for (final ledger in ledgers)
      if (!ledger.readOnly) ledger,
  ];
}

Future<List<ReportSchedule>> listSchedules() async => [
  for (final row in await ApiClient.instance.reportSchedules())
    ReportSchedule.fromJson((row as Map).cast<String, dynamic>()),
];

extension ScheduleSettings on ReportSchedule {
  Map<String, dynamic> get settings => {
    'ledgerId': ledgerId,
    'freq': freq,
    'hour': hour,
    'minute': minute,
    'weekday': weekday,
    'dayOfMonth': dayOfMonth,
    'enabled': enabled,
  };

  bool same(Map<String, dynamic> body) =>
      settings.entries.every((entry) => body[entry.key] == entry.value);

  /// 有沒有被別的裝置改過。每次寄出伺服器也會更新 `updatedAt`，不能拿來比，
  /// 所以只看設定的內容。
  int get version => Object.hashAll(settings.values);
}

/// 寄送的 API 不核對版本，這裡的版本也不是修改時間，所以不送 `expectedUpdatedAt`。
final scheduleTable = PlanTable<ReportSchedule>(
  list: listSchedules,
  idOf: (item) => item.id,
  version: (item) => item.version,
  bodyOf: (item) => item.settings,
  same: (item, body) => item.same(body),
  put: (id, body) => ApiClient.instance.updateReportSchedule(
    id,
    {...body}..remove('expectedUpdatedAt'),
  ),
  delete: (id, {expectedUpdatedAt}) =>
      ApiClient.instance.deleteReportSchedule(id),
);

class ScheduleSource extends PlanSource<ScheduleBook> {
  Future<AppUser?> _me() async {
    try {
      return AppUser.fromJson(await api.me());
    } catch (_) {
      return data?.user;
    }
  }

  @override
  Future<ScheduleBook> fetch() async {
    final (schedules, ledgers, user) = await (
      listSchedules(),
      api.ledgers(),
      _me(),
    ).wait;
    return ScheduleBook(schedules, [
      for (final row in ledgers)
        LedgerOption.fromJson((row as Map).cast<String, dynamic>()),
    ], user);
  }
}
