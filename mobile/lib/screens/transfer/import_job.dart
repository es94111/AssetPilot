import 'package:flutter/foundation.dart';

import '../../api/transfer_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_changes.dart';
import 'csv_rows.dart';
import 'import_check.dart';
import 'import_draft.dart';
import 'import_modules.dart';
import 'tracked_job.dart';

/// 檔案的一列為什麼沒有匯入，或要留意什麼。
typedef ImportIssue = ({int? row, String reason});

class ImportReply {
  const ImportReply({
    required this.imported,
    required this.same,
    required this.failed,
    this.errors = const [],
    this.warnings = const [],
    this.categories = const [],
    this.accounts = const [],
  });

  /// 三個不重疊的數字：寫入、帳上已經有的、有問題的。
  final int imported, same, failed;

  /// 從操作紀錄查到結果時沒有明細。
  final List<ImportIssue> errors, warnings;

  /// 自動建立的分類與帳戶。
  final List<String> categories, accounts;
}

class ImportOrder extends JobOrder {
  const ImportOrder({
    required super.action,
    required super.name,
    required super.ledgerId,
    required this.kind,
    required this.sent,
    required this.extra,
    this.file,
    this.fileRows = const [],
  });

  final TransferKind kind;

  /// 送出幾筆；欄位錯開、沒有送出的有幾筆。
  final int sent, extra;

  /// 上次關掉 App 之後就沒有內容了，不能下載沒成功的那幾列。
  final CsvFile? file;
  final List<int> fileRows;

  @override
  bool matches(OperationRecord record) => record.count('rows') == sent;

  @override
  Map<String, dynamic> toJson() => {
    'name': name,
    'ledger': ledgerId,
    'kind': kind.name,
    'sent': sent,
    'extra': extra,
  };
}

/// 正在做或剛做完的匯入。
class ImportJob extends TrackedJob<ImportOrder, ImportReply> {
  ImportJob._() : super('assetpilot.transfer.import.v1');

  static final instance = ImportJob._();

  /// 送出的那一份。離開頁面再回來，檔案和對應好的欄位都還在，沒做成可以再按一次。
  ImportDraft? draft;

  Future<void> send(ImportDraft draft, {String? user}) async {
    final picked = draft.picked;
    if (busy || picked == null || !draft.ready) return;
    this.draft = draft;
    final module = draft.module, rows = draft.sent;
    final order = ImportOrder(
      action: module.action,
      name: picked.name,
      ledgerId: draft.ledgerId,
      kind: module.kind,
      sent: rows.length,
      extra: picked.csv.extra.length,
      file: picked.csv,
      fileRows: picked.fileRows,
    );
    await start(
      order,
      user: user,
      send: () async =>
          _read(await api.importRows(module.importPath, rows), order),
    );
  }

  @override
  void clear() {
    draft = null;
    super.clear();
  }

  @override
  void ended() {
    if (phase == JobPhase.done) {
      draft?.drop();
      draft = null;
    } else {
      // 可能已經寫進去了，會略過幾筆要重新算。
      draft?.count();
    }
  }

  static ImportReply _read(Object? reply, ImportOrder order) {
    if (reply is! Map || reply['imported'] is! num) {
      throw const FormatException('Invalid import reply');
    }
    List<Map> list(String key) => [
      if (reply[key] case final List rows) ...rows.whereType<Map>(),
    ];
    List<ImportIssue> issues(String key) => [
      for (final item in list(key))
        (
          row: item['row'] is num
              ? fileRowOf((item['row'] as num).toInt(), order.fileRows)
              : null,
          reason: '${item['reason'] ?? item['type'] ?? ''}',
        ),
    ];
    final created = reply['created'];
    List<String> names(String key) => [
      if (created is Map && created[key] is List)
        for (final name in created[key] as List) '$name',
    ];
    final refused = issues('errors');
    final skipped = (reply['skipped'] as num?)?.toInt() ?? 0;
    final same = skipped - refused.length;
    return ImportReply(
      imported: (reply['imported'] as num).toInt(),
      same: same < 0 ? 0 : same,
      failed: refused.length + order.extra,
      errors: [
        ...refused,
        for (final row in order.file?.extra ?? const <int>[])
          (row: row, reason: trKey('uiTransferProblemExtra')),
      ]..sort((a, b) => (a.row ?? 0).compareTo(b.row ?? 0)),
      warnings: issues('warnings'),
      categories: names('categories'),
      accounts: names('accounts'),
    );
  }

  @override
  ImportReply resultFrom(OperationRecord record) {
    final failed = record.count('errors');
    return ImportReply(
      imported: record.count('imported'),
      same: record.count('skipped') - failed,
      failed: failed + order!.extra,
    );
  }

  @override
  ImportOrder orderFrom(Map<String, dynamic> json) {
    final kind = TransferKind.values.byName('${json['kind']}');
    return ImportOrder(
      action: moduleOf(kind).action,
      name: '${json['name']}',
      ledgerId: '${json['ledger']}',
      kind: kind,
      sent: json['sent'] as int,
      extra: json['extra'] as int,
    );
  }

  @override
  Future<bool?> stillRunning(ImportOrder order) async =>
      moduleOf(order.kind).progress
      ? (await api.importProgress()).running
      : null;

  @override
  String? refusal(ApiException error) {
    if (error.statusCode == 413) {
      return trKey('featuresDataTransferMessagesImportTooLarge');
    }
    // 伺服器沒有寫給人看的說明時，自己說明。
    final plain =
        error.serverOld ||
        error.message.runes.any((c) => c > 0x7f) &&
            !error.message.contains('HTTP');
    return plain ? null : failedText;
  }

  @override
  String get failedText =>
      trKey('featuresDataTransferMessagesImportNotWritten');
  @override
  String get missingText => trKey('uiAppTransferNotReceived');
  @override
  String get unsureText => trKey('uiTransferImportUnsure');
}

/// 這本帳進行中的匯入，沒有時是 null。
///
/// [sending] 是這支手機剛送出的，會一直問到 [stop]。不是的話先問一次，有在做才繼續：
/// 可能是別台裝置，或上次離開時還沒做完的。
class ImportWatch extends ValueNotifier<ImportProgress?> {
  ImportWatch(this.ledgerId, {this.sending = false}) : super(null) {
    _ask();
  }

  final String ledgerId;
  final bool sending;
  bool _on = true;

  @override
  void dispose() {
    _on = false;
    super.dispose();
  }

  Future<void> _ask() async {
    final api = ApiClient.instance;
    var seen = false;
    while (_on) {
      ImportProgress? now;
      try {
        now = await api.inLedger(ledgerId, api.importProgress);
      } catch (_) {
        // 進度問不到不影響匯入。
      }
      if (!_on) return;
      if (now != null) value = now.running ? now : null;
      if (value != null) seen = true;
      if (!sending && value == null && (now != null || !seen)) {
        if (seen) ledgerChanges.value++;
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }
}
