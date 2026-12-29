import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../../api/invoices_api.dart';
import '../../l10n.dart';
import '../../ledger_changes.dart';
import '../../offline/connectivity_service.dart';
import '../plan/plan_save.dart' show planUncertain;
import '../transactions/tx_refs.dart';
import 'invoice_match.dart';
import 'invoice_models.dart';
import 'invoice_pages.dart';
import 'invoice_words.dart';

enum InvoiceTab { todo, linked, skipped, all }

/// 改一張發票的結果。[problem] 是 null 就是改好了，[invoice] 是現在的內容。
typedef InvoiceChange = ({
  InvoiceDetail? invoice,
  String? problem,

  /// 內容已經和畫面不同，或發票不在了，要重新讀取。
  bool stale,
});

/// 發票頁的資料：清單、篩選、正在看哪一張、連線設定。整頁固定在打開時的那本帳。
class InvoicesStore extends ChangeNotifier {
  InvoicesStore() : ledgerId = ApiClient.instance.activeLedgerId {
    for (final pages in [unlinked, _linked, _all]) {
      pages.addListener(_tell);
    }
    ledgerRevision.addListener(_onRevision);
    _online.addListener(_catchUp);
    unawaited(unlinked.reload());
    unawaited(loadSettings());
    unawaited(loadRefs());
  }

  final String ledgerId;

  /// 還沒綁定的一定全部讀進來，才能一張一張處理完。其他的要找東西時才往前讀。
  late final unlinked = InvoicePages('unlinked', ledgerId: ledgerId, until: '');
  late final _linked = InvoicePages('linked', ledgerId: ledgerId);
  late final _all = InvoicePages(null, ledgerId: ledgerId);
  final _online = ConnectivityService.instance.isOnline;
  bool _disposed = false;

  InvoiceTab tab = InvoiceTab.todo;
  String search = '';
  String period = '';

  /// 正在看的那一張。
  String? openId;

  InvoiceSettings? settings;
  bool settingsFailed = false;

  TxRefs? refs;
  bool refsFailed = false;

  /// 剛從伺服器拿到新內容的發票，正在看那一張的畫面跟著換。
  final updated = ValueNotifier<InvoiceDetail?>(null);

  @override
  void dispose() {
    _disposed = true;
    ledgerRevision.removeListener(_onRevision);
    _online.removeListener(_catchUp);
    for (final pages in [unlinked, _linked, _all]) {
      pages.dispose();
    }
    updated.dispose();
    super.dispose();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  final _session = ApiClient.instance.captureSession();

  T run<T>(T Function() action) =>
      ApiClient.instance.inLedger(ledgerId, action, session: _session);

  // ── 清單 ───────────────────────────────────────────────────

  InvoiceCounts? get counts => unlinked.data?.counts;

  InvoicePages get source => switch (tab) {
    InvoiceTab.todo || InvoiceTab.skipped => unlinked,
    InvoiceTab.linked => _linked,
    InvoiceTab.all => _all,
  };

  List<Invoice> get _open => unlinked.data?.invoices ?? const [];

  List<Invoice> get todo => [
    for (final invoice in _open)
      if (invoice.pending) invoice,
  ];

  List<Invoice> get rows => switch (tab) {
    InvoiceTab.todo => todo,
    InvoiceTab.skipped => [
      for (final invoice in _open)
        if (!invoice.pending) invoice,
    ],
    _ => source.data?.invoices ?? const [],
  };

  bool get filtered => search.trim().isNotEmpty || period.isNotEmpty;

  int countOf(InvoiceTab tab, InvoiceCounts counts) => switch (tab) {
    InvoiceTab.todo => counts.pending,
    InvoiceTab.linked => counts.linked,
    InvoiceTab.skipped => counts.unlinked - counts.pending,
    InvoiceTab.all => counts.total,
  };

  /// [keepOpen] 用在沒有換分頁，只是改了要找什麼。
  void show(
    InvoiceTab next, {
    String? search,
    String? period,
    bool keepOpen = false,
  }) {
    if (!keepOpen) openId = null;
    tab = next;
    this.search = search ?? this.search;
    this.period = period ?? this.period;
    if (source != unlinked) {
      final until = this.search.trim().isNotEmpty
          ? ''
          : this.period.isEmpty
          ? null
          : periodStart(this.period);
      if (source.data == null || source.until != until) {
        unawaited(source.seek(until));
      }
    }
    _tell();
  }

  Future<void> refresh() => Future.wait([
    unlinked.reload(),
    if (source != unlinked) source.reload(),
    loadSettings(),
    if (refs == null) loadRefs(),
  ]);

  /// 帳上變了，可能是這一頁剛改的，也可能是別的地方。
  void _onRevision() {
    unawaited(unlinked.reload());
    for (final pages in [_linked, _all]) {
      pages == source ? unawaited(pages.reload()) : pages.forget();
    }
  }

  void _catchUp() {
    if (!_online.value) return;
    if (unlinked.error != null || source.error != null || settingsFailed) {
      unawaited(refresh());
    }
    if (refsFailed) unawaited(loadRefs());
  }

  Future<void> loadSettings() async {
    try {
      settings = invoiceSettings(await run(ApiClient.instance.invoiceSettings));
      settingsFailed = false;
    } catch (_) {
      settingsFailed = true;
    }
    _tell();
  }

  Future<void> loadRefs() async {
    refsFailed = false;
    _tell();
    try {
      refs = await run(TxRefs.load);
    } catch (_) {
      refsFailed = true;
    }
    _tell();
  }

  // ── 正在看的那一張 ─────────────────────────────────────────

  List<String> get todoIds => [for (final invoice in todo) invoice.id];

  void open(String? id) {
    openId = id;
    _tell();
  }

  /// 這一張決定好了：在「待確認」裡就接著看下一張，沒有下一張就關上。
  /// [queue] 是決定以前的順序，現在這張已經不在清單裡了。
  void decided(String id, List<String> queue) {
    if (tab != InvoiceTab.todo || openId != id) return;
    final left = todoIds;
    open(
      nextAfter([
        for (final other in queue)
          if (other == id || left.contains(other)) other,
      ], id),
    );
  }

  void take(InvoiceDetail next) {
    if (_disposed) return;
    for (final pages in [unlinked, _linked, _all]) {
      pages.replace(next);
    }
    updated.value = next;
  }

  Future<InvoiceDetail> read(String id) async => InvoiceDetail.fromJson(
    await run(() => ApiClient.instance.invoiceDetail(id)),
  );

  /// 別的地方動過這一張，換上現在的內容。讀不到就等清單自己更新。
  Future<void> reread(String id) async {
    if (_disposed) return;
    try {
      take(await read(id));
    } catch (_) {}
  }

  Future<InvoiceDetail> write(String id, Map<String, dynamic> change) async {
    final next = InvoiceDetail.fromJson(
      await sendChange(
        () => run(() => ApiClient.instance.updateInvoice(id, change)),
      ),
    );
    if (next.id != id) throw const FormatException('不是這張發票');
    take(next);
    return next;
  }

  /// 剛斷線時，伺服器可能還在處理，等一下再問才準。
  static const _settle = Duration(milliseconds: 1200);

  /// 改發票。沒收到回應時先去問有沒有改好，問不到才說不確定。
  Future<InvoiceChange> change(
    String id,
    Map<String, dynamic> change,
    bool Function(InvoiceDetail now) done,
  ) async {
    try {
      return (invoice: await write(id, change), problem: null, stale: false);
    } catch (error) {
      if (!planUncertain(error)) {
        return (
          invoice: null,
          problem: invoiceReason(error),
          stale:
              error is ApiException &&
              const [404, 409].contains(error.statusCode),
        );
      }
    }
    await Future<void>.delayed(_settle);
    try {
      final now = await read(id);
      take(now);
      return (
        invoice: now,
        problem: done(now) ? null : trKey('uiInvoicesNotSaved'),
        stale: false,
      );
    } catch (_) {
      return (invoice: null, problem: trKey('uiInvoicesUnsure'), stale: false);
    }
  }
}
