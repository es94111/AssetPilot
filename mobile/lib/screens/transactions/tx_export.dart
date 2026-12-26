import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../api/transactions_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../../platform/exchange_folder.dart';
import '../../platform/file_exchange.dart';
import '../add/plain_error.dart';
import '../plan/plan_save.dart' show planUncertain;
import 'tx_csv.dart';
import 'tx_filter.dart';
import 'tx_refs.dart';

/// 為什麼沒有做完：自己按取消，或條件、帳本、登入的人換了。
enum TxExportStop { cancelled, moved }

/// 把符合 [filter] 的全部交易寫成 CSV。按下去那一刻的條件、帳本和登入都固定，
/// 途中任何一個換了就停下來，不會交出別的條件或別本帳的檔案。
class TxExport extends ChangeNotifier {
  TxExport(this.filter);

  /// 伺服器一次最多給 500 筆。
  static const pageSize = 500;

  final TxFilter filter;
  final _api = ApiClient.instance;
  late final _ledger = _api.activeLedgerId;
  late final _login = (_api.loginCount, _api.isLoggedIn);
  final _stop = Completer<File>();
  TxExportStop? _stopped;

  /// 讀了幾筆、總共幾筆。還沒有回應時都是 0。
  int read = 0, total = 0;

  /// 一次讀不完，要讓人看到進度。
  bool get long => total > pageSize;

  void stop([TxExportStop why = TxExportStop.cancelled]) {
    if (_stopped != null) return;
    _stopped = why;
    // 不等還在路上的那一次回應。
    _stop.completeError(why);
  }

  void _check() {
    if (!isSameLedger(_ledger, _api.activeLedgerId) ||
        _login != (_api.loginCount, _api.isLoggedIn)) {
      stop(TxExportStop.moved);
    }
  }

  /// 停下來以後才收到的回應不能用。
  void _alive() {
    _check();
    if (_stopped case final why?) throw why;
  }

  /// 做好的檔案，由呼叫的人存起來或刪掉。沒有做完時丟出 [TxExportStop] 或原因。
  Future<File> run() async {
    _check(); // 先記下現在的帳本和登入
    _api.activeLedgerChanges.addListener(_check);
    _api.authState.addListener(_check);
    final work = _api.inLedger(_ledger, _build);
    unawaited(
      work.then((file) {
        if (_stopped != null) unawaited(ExchangeFolder.remove(file));
      }, onError: (_) {}),
    );
    try {
      return await Future.any([work, _stop.future]);
    } finally {
      _api.activeLedgerChanges.removeListener(_check);
      _api.authState.removeListener(_check);
    }
  }

  Future<File> _build() async {
    final rows = await _readAll();
    // 名稱最後才讀，剛才讀到的交易用到的帳戶和分類都會在。
    final refs = await TxRefs.load();
    _alive();
    final lines = txCsvLines(
      rows,
      accounts: refs.accounts,
      categories: refs.categories,
    );
    File? file;
    try {
      file = File('${(await ExchangeFolder.newPlace()).path}/transactions.csv');
      final out = await file.open(mode: FileMode.writeOnly);
      try {
        // 分次寫，幾萬筆時畫面才不會停住。
        final part = StringBuffer();
        for (final line in lines) {
          part.write(line);
          if (part.length < 64 * 1024) continue;
          await out.writeString('$part');
          part.clear();
          _alive();
        }
        await out.writeString('$part');
      } finally {
        await out.close();
      }
      _alive();
      return file;
    } catch (error) {
      if (file != null) await ExchangeFolder.remove(file);
      if (error is FileSystemException) {
        throw FileTrouble(trKey('uiAppFileNoRoom'));
      }
      rethrow;
    }
  }

  /// 讀到一半有人記帳或刪帳，頁與頁之間會錯開，從頭再讀才不會漏。讀了三次都這樣
  /// 就不匯出，不能交出少了幾筆的檔案。和網頁相同。
  Future<List<TxCsvRow>> _readAll() async {
    for (var tries = 0; tries < 3; tries++) {
      final (rows, whole) = await _readOnce();
      if (whole) return rows;
    }
    throw AddRefusal(trKey('uiTxExportChanging'));
  }

  Future<(List<TxCsvRow>, bool)> _readOnce() async {
    final rows = <TxCsvRow>[], known = <String>{}, totals = <int>{};
    for (var page = 1; ; page++) {
      final got = await _api.transactionPage(
        filter.query,
        page: page,
        limit: pageSize,
      );
      _alive();
      for (final item in got.items) {
        final row = TxCsvRow.fromJson(item as Map);
        if (known.add(row.id)) rows.add(row);
      }
      totals.add(got.total);
      read = rows.length;
      total = got.total;
      notifyListeners();
      if (got.items.isEmpty || page >= got.pages) break;
    }
    return (rows, totals.length == 1 && rows.length == totals.single);
  }
}

/// 沒有匯出的原因。伺服器用中文說明的照它說。
String txExportError(Object error) => switch (error) {
  TxExportStop() => trKey('uiAppTxExportMoved'),
  AddRefusal(:final message) => message,
  ApiException(statusCode: 0) => trKey('uiTxNoConnection'),
  _ when planUncertain(error) => trKey('uiInvestListExportFailed'),
  _ => plainError(error),
};
