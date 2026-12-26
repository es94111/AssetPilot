import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../../api/invoices_api.dart';
import 'invoice_models.dart';

typedef InvoiceBatch = ({
  List<Invoice> invoices,
  InvoiceCounts counts,
  int pages,

  /// 後面還有沒讀的。
  bool more,
});

/// 一種狀態的發票，由新到舊。
///
/// 伺服器不能搜尋也不能依期別篩選，要找的時候得先讀進來，還沒讀完時由畫面說明。
class InvoicePages extends ChangeNotifier {
  InvoicePages(this.status, {required this.ledgerId, this.until});

  /// 伺服器一次最多給 100 張。
  static const pageSize = 100;

  /// linked、unlinked，全部是 null。
  final String? status;
  final String ledgerId;

  /// 一路讀到哪一天：空字串是全部讀完，null 是只讀需要的頁數。
  String? until;

  InvoiceBatch? data;
  Object? error;
  bool loading = false;
  int _request = 0;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  int get _held => data?.pages ?? 0;

  /// 重新讀取。先在旁邊讀好同樣的頁數，再一次換上，清單才不會縮短又變長。
  Future<void> reload() => _read(null, _held == 0 ? 1 : _held);

  Future<void> more() => _read(data, _held + 1);

  /// 讀到 [day] 為止，已經讀過的不重讀。
  Future<void> seek(String? day) {
    until = day;
    return _read(data, _held == 0 ? 1 : _held);
  }

  bool _enough(InvoiceBatch held, int wanted) {
    if (!held.more) return true;
    final until = this.until;
    if (held.pages < wanted || until == '') return false;
    if (until == null) return true;
    final last = held.invoices.lastOrNull?.issueDate;
    return last != null && last.compareTo(until) < 0;
  }

  int _total(InvoiceCounts counts) => switch (status) {
    'linked' => counts.linked,
    'unlinked' => counts.unlinked,
    _ => counts.total,
  };

  Future<void> _read(InvoiceBatch? from, int wanted) async {
    final request = ++_request;
    final api = ApiClient.instance;
    var held = from;
    loading = true;
    error = null;
    _tell();
    try {
      while (held == null || !_enough(held, wanted)) {
        final page = (held?.pages ?? 0) + 1;
        final reply = await api.inLedger(
          ledgerId,
          () => api.invoices(page: page, limit: pageSize, status: status),
        );
        // 比較慢的舊回應不能蓋掉新的。
        if (request != _request || _disposed) return;
        final counts = invoiceCounts(
          (reply['counts'] as Map).cast<String, dynamic>(),
        );
        final total = _total(counts);
        // 讀到一半有發票換了狀態，頁與頁之間會錯開，從頭再讀才不會漏。
        if (held != null && _total(held.counts) != total) {
          held = null;
          continue;
        }
        final rows = [
          for (final row in (reply['invoices'] as List).cast<Map>())
            Invoice.fromJson(row.cast<String, dynamic>()),
        ];
        final known = {...?held?.invoices.map((invoice) => invoice.id)};
        held = (
          invoices: [
            ...?held?.invoices,
            ...rows.where((invoice) => !known.contains(invoice.id)),
          ],
          counts: counts,
          pages: page,
          more: rows.isNotEmpty && page * pageSize < total,
        );
        if (from != null || page >= _held) {
          data = held;
          _tell();
        }
      }
      data = held;
    } catch (problem) {
      if (request == _request) error = problem;
    }
    if (request != _request) return;
    loading = false;
    _tell();
  }

  /// 剛改好的一張先換上，不等整份重讀。狀態不同的就從這份清單拿掉。
  void replace(Invoice next) {
    final now = data;
    if (now == null) return;
    final old = now.invoices
        .where((invoice) => invoice.id == next.id)
        .firstOrNull;
    if (old == null) return;
    final moved = old.linked != next.linked;
    final step = !moved
        ? 0
        : next.linked
        ? 1
        : -1;
    final counts = now.counts;
    data = (
      invoices: [
        for (final invoice in now.invoices)
          if (invoice.id != next.id)
            invoice
          else if (!moved || status == null)
            next,
      ],
      counts: (
        total: counts.total,
        linked: counts.linked + step,
        unlinked: counts.unlinked - step,
        pending:
            counts.pending + (next.pending ? 1 : 0) - (old.pending ? 1 : 0),
      ),
      pages: now.pages,
      more: now.more,
    );
    _tell();
  }

  /// 不看的那一份帳上變了，下次打開再讀。
  void forget() {
    _request++;
    data = null;
    error = null;
    loading = false;
  }
}
