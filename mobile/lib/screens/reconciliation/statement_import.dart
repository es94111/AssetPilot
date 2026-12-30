import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../api/reconciliation_api.dart';
import '../../api_client.dart';
import '../../files/delimited_text.dart';
import '../../files/text_file.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../offline/connectivity_service.dart';
import '../../platform/file_exchange.dart';
import '../add/plain_error.dart';
import '../plan/plan_save.dart' show planUncertain;
import 'gap.dart';
import 'limits.dart';
import 'reconcile_progress.dart';
import 'reconcile_sources.dart';
import 'statement.dart';
import 'statement_guess.dart';

/// 選好的檔案。[csv] 為 false 時是 OFX、QFX，格式固定。
typedef PickedStatement = ({String name, String text, bool csv});

/// 出錯的地方，畫面把說明放在那個欄位下面。
enum ImportSpot { file, account, form }

/// 哪裡出錯與原因。[rows] 是伺服器看不懂的每一列。
typedef ImportProblem = ({ImportSpot spot, String text, List<String> rows});

/// 匯入一份明細：選檔案、判斷格式、送出比對。
class StatementImport extends ChangeNotifier {
  StatementImport({
    required this.refs,
    required this.formats,
    required this.history,
    this._accountId = '',
  }) {
    refs.addListener(_onRefs);
  }

  static const extensions = ['ofx', 'qfx', 'csv', 'txt'];

  /// 伺服器最多收 10 MB。先擋下來，才不會傳了半天才被拒絕。
  static const _maxBytes = 10 * 1024 * 1024;

  /// 超過這個大小就在背景讀。十萬列要好幾秒，畫面會停住不動。
  static const _slowBytes = 256 * 1024;

  /// 全部帳戶一起比。
  static const all = 'all';

  final RefsSource refs;
  final FormatsSource formats;
  final HistorySource history;
  final _api = ApiClient.instance;

  /// 打開這一頁時的帳本。比對要好一陣子，中途換了帳本也要送到原本那本。
  final ledgerId = ApiClient.instance.activeLedgerId;

  String _accountId;
  PickedStatement? file;
  StatementFormat? format;

  /// 用哪一個存好的格式。手動改了任何一格就不算了。
  String formatId = '';

  /// 格式還是自動猜的，沒有人改過。
  bool _guessed = false;

  /// 「檔案格式」有沒有打開。
  bool adjusting = false;
  bool skipBad = false;
  bool busy = false;

  /// 正在讀剛選的檔案，只有大檔案才會看到。
  bool reading = false;
  ImportProblem? problem;

  List<DelimitedRow> _rows = const [];
  List<String> headers = const [];
  ({FormatProblem problem, String column})? formatProblem;
  List<StatementRow> good = const [], bad = const [];
  List<StatementRow> _read = const [];

  /// 引號沒有關好的第一列，沒有時是 0。
  int openQuote = 0;

  /// 檔案裡有幾個字讀不出來。
  int garbled = 0;

  /// OFX 裡至少有幾筆。
  int _trades = 0;

  /// 要比對幾筆，超過伺服器一次收的上限就不能送。
  int get total => file?.csv == false ? _trades : good.length;
  bool get tooMany => file != null && total > maxStatementRows;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    refs.removeListener(_onRefs);
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _onRefs() {
    if (_guessed && !busy) _guess();
    _changed();
  }

  Account? get account => refs.data?.account(_accountId);

  /// 選了哪個帳戶，空字串是還沒選。別頁帶來的帳戶已經刪掉或不在這一本帳本時，
  /// 不能默默送出。
  String get accountId =>
      _accountId == all || account != null ? _accountId : '';

  bool get _card => account?.category == 'credit_card';

  /// 帳戶清單還沒讀好，或檔案看不懂，還不能送出。
  bool get blocked =>
      reading ||
      refs.data == null && _accountId != all ||
      tooMany ||
      file?.csv == true &&
          (openQuote > 0 ||
              formatProblem != null ||
              good.isEmpty ||
              bad.isNotEmpty && !skipBad);

  void chooseAccount(String id) {
    _accountId = id;
    problem = null;
    // 先選檔案、後選信用卡時，正負號要照信用卡重新判斷。
    if (_guessed) _guess();
    _changed();
  }

  void setSkipBad(bool value) {
    skipBad = value;
    _changed();
  }

  void toggleAdjusting() {
    adjusting = !adjusting;
    _changed();
  }

  void changeFormat(StatementFormat next) {
    _guessed = false;
    formatId = '';
    skipBad = false;
    problem = null;
    _use(next);
    _changed();
  }

  void applySaved(SavedFormat saved) {
    changeFormat(fitFormat(saved.format!, file!.text));
    formatId = saved.id;
    _changed();
  }

  /// [saved] 剛存成 [id]。存的時候換了帳戶或檔案，現在的格式就不是存好的那個。
  void useSaved(String id, StatementFormat saved) {
    if (!identical(saved, format)) return;
    formatId = id;
    // 存好就是確認過的，之後選了信用卡也不再自動改正負號。
    _guessed = false;
    _changed();
  }

  /// 正在用的格式剛刪掉，內容照樣留著。
  void forgetSaved() {
    formatId = '';
    _changed();
  }

  void _guess() {
    final next = guessFormat(file!.text, card: _card);
    if (next.card != format?.card) _use(next);
  }

  void _use(StatementFormat next) => _show(
    _readAs(
      file!.text,
      next,
      next.delimiter == format?.delimiter && _rows.isNotEmpty ? _rows : null,
    ),
  );

  void _show(_Reading now) {
    format = now.format;
    _rows = now.rows;
    headers = now.headers;
    formatProblem = now.problem;
    _read = now.read;
    openQuote = _rows.indexWhere((row) => row.broken) + 1;
    good = [
      for (final row in _read)
        if (row.problem == null) row,
    ];
    bad = [
      for (final row in _read)
        if (row.problem != null) row,
    ];
  }

  void _fail(ImportSpot spot, String key) => _failWith(spot, trKey(key));

  void _failWith(ImportSpot spot, String text) {
    problem = (spot: spot, text: text, rows: const []);
    _changed();
  }

  Future<void> pick() async {
    if (busy || reading) return;
    final PickedFile? picked;
    try {
      picked = await FileExchange.instance.pick(extensions: extensions);
    } on FileTrouble catch (trouble) {
      return _failWith(ImportSpot.file, trouble.message);
    } catch (_) {
      return _fail(ImportSpot.file, 'uiReconcileImportUnreadable');
    }
    if (picked == null || _disposed) return;
    problem = null;
    if (picked.size > _maxBytes) {
      unawaited(picked.discard());
      return _fail(ImportSpot.file, 'uiReconcileImportTooLarge');
    }
    final csv = !_isOfx(picked.name);
    final saved = csv ? formats.data ?? const <SavedFormat>[] : null;
    final _Opened opened;
    try {
      if (picked.size > _slowBytes) {
        reading = true;
        _changed();
        opened = await _openAside(picked.file.path, saved, _card);
      } else {
        opened = _openFile(picked.file.path, saved, _card);
      }
    } catch (_) {
      reading = false;
      return _fail(ImportSpot.file, 'uiReconcileImportUnreadable');
    } finally {
      unawaited(picked.discard());
    }
    reading = false;
    if (opened.text.trim().isEmpty) {
      return _fail(ImportSpot.file, 'uiReconcileImportEmptyFile');
    }
    _open((name: picked.name, text: opened.text, csv: csv), opened);
  }

  static bool _isOfx(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.ofx') || lower.endsWith('.qfx');
  }

  void _open(PickedStatement next, _Opened opened) {
    file = next;
    garbled = opened.garbled;
    _trades = opened.trades;
    format = null;
    formatId = opened.formatId;
    skipBad = false;
    adjusting = false;
    _guessed = false;
    _rows = const [];
    if (opened.reading case final now?) {
      _show(now);
      _guessed = formatId.isEmpty;
      // 讀檔案的時候帳戶可能才剛讀到。
      if (_guessed) _guess();
      adjusting = formatProblem != null || good.isEmpty;
    }
    _changed();
  }

  /// 送出比對，回傳這一次的識別碼。沒有比對成時是 null，原因在 [problem]。
  Future<String?> compare() async {
    if (busy || reading) return null;
    final file = this.file, chosen = accountId;
    if (file == null) {
      _fail(ImportSpot.file, 'uiReconcileImportNeedFile');
      return null;
    }
    if (chosen.isEmpty) {
      _fail(ImportSpot.account, 'uiReconcileImportNeedAccount');
      return null;
    }
    if (blocked) return null;
    if (!ConnectivityService.instance.online) {
      _fail(ImportSpot.form, 'uiReconcileImportOffline');
      return null;
    }
    final ready = file.csv
        ? prepareStatement(file.text, _rows, format!, _read)
        : null;
    final body = {
      'format': file.csv ? 'csv' : 'ofx',
      'content': ready?.content ?? file.text,
      'filename': file.name,
      if (chosen != all) 'accountId': chosen,
      'profile': ?ready?.format.toJson(),
      'sourceKind': _card ? 'credit_card' : 'bank',
    };
    // 伺服器收不下的先擋，才不會傳了半天才被拒絕。
    final size = bodySize(body);
    if (size > maxRequestBytes) {
      _failWith(
        ImportSpot.form,
        trKey('uiReconcileImportTooBig', {
          'size': megabytes(size),
          'max': megabytes(maxRequestBytes),
        }),
      );
      return null;
    }
    busy = true;
    problem = null;
    _changed();
    try {
      final id = await _api.inLedger(ledgerId, () => _send(body));
      if (ready != null && ready.lines.isNotEmpty) {
        await ReconcileProgressStore.update(
          ledgerId,
          id,
          (before) => before.withLines(ready.lines),
        );
      }
      return id;
    } on _NotFound catch (error) {
      // 不確定有沒有比對完成，重讀歷次對帳讓人自己看。
      unawaited(history.load());
      _failWith(ImportSpot.form, error.text);
    } catch (error) {
      problem = (
        spot: ImportSpot.form,
        text: plainError(error),
        rows: _badRows(error, ready?.lines ?? const []),
      );
    } finally {
      busy = false;
      _changed();
    }
    return null;
  }

  /// 送出去的內容可能略過了幾列，[lines] 用來換回檔案裡的第幾列。
  static List<String> _badRows(Object error, List<int> lines) => [
    if (error is ApiException)
      for (final (:line, :reason) in error.badRows.take(20))
        trKey('featuresReconciliationMessagesRowError', {
          'line': line == null ? '?' : lines.elementAtOrNull(line - 1) ?? line,
          'reason': reason,
        }),
  ];

  Future<String> _send(Map<String, dynamic> body) async {
    // 先記下已經有哪些紀錄。沒收到回應時，只有這次才多出來的才可能是這次的結果。
    // 讀不到就不猜。
    final before = await _sessions();
    try {
      return await _api.reconcileImport(body);
    } catch (error) {
      if (!planUncertain(error)) rethrow;
      // 沒收到回應時可能已經比對好了。先去歷次紀錄找，找到就直接打開，不必再送一次。
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      final seen = {for (final one in before ?? const []) one.id};
      final now = before == null ? null : await _sessions();
      for (final one in now ?? const <ReconcileSession>[]) {
        if (seen.contains(one.id) || one.filename != body['filename']) continue;
        if (await _isFor(one.id, body['accountId'])) return one.id;
      }
      throw _NotFound(
        trKey(
          _explained(error)
              ? 'uiReconcileImportFailed'
              : 'uiReconcileImportNoReply',
        ),
      );
    }
  }

  Future<List<ReconcileSession>?> _sessions() async {
    try {
      return [
        for (final row in await _api.reconcileSessions())
          ReconcileSession.fromJson(row),
      ];
    } catch (_) {
      return null;
    }
  }

  /// 清單沒有寫是哪個帳戶，要打開來看。
  Future<bool> _isFor(String id, Object? accountId) async {
    try {
      final reply = await _api.reconcileSession(id);
      final session = (reply['session'] as Map).cast<String, dynamic>();
      return ReconcileSession.fromJson(session).accountId == (accountId ?? '');
    } catch (_) {
      return false;
    }
  }

  /// 伺服器自己說明了哪裡出錯，就是確定沒有比對成。中間的機器回的錯誤不算，
  /// 伺服器可能還在算。
  static bool _explained(Object error) =>
      error is ApiException &&
      error.statusCode >= 500 &&
      !const {502, 504}.contains(error.statusCode) &&
      (error.code.isNotEmpty || !error.message.contains('HTTP'));
}

class _NotFound implements Exception {
  const _NotFound(this.text);

  final String text;
}

/// 照一種格式讀出來的樣子。
typedef _Reading = ({
  StatementFormat format,
  List<DelimitedRow> rows,
  List<String> headers,
  ({FormatProblem problem, String column})? problem,
  List<StatementRow> read,
});

/// [rows] 是已經用同一個分隔符號切好的。
_Reading _readAs(
  String text,
  StatementFormat format, [
  List<DelimitedRow>? rows,
]) {
  final lines = rows ?? splitRows(text, format.delimiter);
  final headers = headersOf(lines, format);
  final problem = checkFormat(format, headers);
  return (
    format: format,
    rows: lines,
    headers: headers,
    problem: problem,
    read: problem == null
        ? readStatement(lines, format, headers: headers)
        : const [],
  );
}

/// 剛打開的檔案。[reading] 是 null 時是 OFX 或空的檔案；[formatId] 是用了哪一個
/// 存好的格式，空字串是自動猜的。
typedef _Opened = ({
  String text,
  int garbled,
  int trades,
  String formatId,
  _Reading? reading,
});

/// [saved] 是存好的格式，OFX 不用格式時是 null。
_Opened _openFile(String path, List<SavedFormat>? saved, bool card) {
  final text = decodeText(File(path).readAsBytesSync());
  final csv = saved != null && text.trim().isNotEmpty;
  final known = csv ? knownFormat(saved, text) : null;
  return (
    text: text,
    garbled: unreadable(text),
    trades: saved == null ? countOfx(text) : 0,
    formatId: known?.id ?? '',
    reading: csv
        ? _readAs(
            text,
            known == null
                ? guessFormat(text, card: card)
                : fitFormat(known.format!, text),
          )
        : null,
  );
}

/// 放在類別外面，才不會把整個畫面一起送過去。
Future<_Opened> _openAside(String path, List<SavedFormat>? saved, bool card) =>
    Isolate.run(() => _openFile(path, saved, card));
