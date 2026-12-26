import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../api/transfer_api.dart';
import '../../api_client.dart';
import '../../files/text_file.dart';
import '../../l10n.dart';
import '../../platform/file_exchange.dart';
import '../add/plain_error.dart';
import 'csv_rows.dart';
import 'import_check.dart';
import 'import_mapping.dart';
import 'import_modules.dart';

typedef PickedCsv = ({
  String name,
  CsvFile csv,
  List<CsvRow> rows,
  List<int> fileRows,
});

/// Android 選檔案時什麼都選得到，要自己看副檔名。沒有副檔名的不擋。
bool hasExtension(String name, List<String> extensions) {
  final dot = name.lastIndexOf('.');
  return dot < 0 || extensions.contains(name.substring(dot + 1).toLowerCase());
}

/// 選好、還沒送出的檔案：是什麼資料、欄位怎麼對應、會新增幾筆。送出以前都不會改到帳。
///
/// 一份只屬於一本帳。換了帳本就換新的一份，不會把這本的檔案匯入到別本。
class ImportDraft extends ChangeNotifier {
  ImportDraft(this.ledgerId);

  static const _extensions = ['csv', 'txt', 'tsv'];
  static const maxBytes = 10 * 1024 * 1024;
  static const maxRows = 20000;

  /// 比這個小的檔案直接解析，比另外開一個執行緒快。
  static const _small = 64 * 1024;

  final String ledgerId;
  final _api = ApiClient.instance;

  PickedCsv? picked;
  TransferKind kind = TransferKind.transactions;
  FieldMap mapping = const {};
  String failure = '';
  bool reading = false;

  /// 整理成伺服器認得的樣子，還有必填的欄位沒對應時是空的。
  List<CsvRow> sent = const [];
  Checked? checked;

  /// 正在和帳上的比對，還不知道會新增幾筆。
  bool counting = false;

  /// 比對過了。讀不到帳上的內容時是 false，略過幾筆要等匯入結果。
  bool known = false;

  int _turn = 0, _count = 0;

  ModuleRule get module => moduleOf(kind);
  List<FieldRule> get missing =>
      picked == null ? const [] : missingFields(module, mapping);
  bool get ready => picked != null && missing.isEmpty;

  /// 不會匯入的欄位要說出來。股票的檔案有些欄位這裡沒列，但伺服器會用（例如交易 ID），
  /// 不能說不會匯入。
  List<String> get unused {
    final csv = picked?.csv;
    if (csv == null) return const [];
    final using = {
      ...mapping.values,
      for (final field in module.fields) ...field.names,
    };
    return [
      for (final name in csv.names)
        if (!using.contains(name) &&
            (!kind.stock || csv.renamed.contains(name)))
          name,
    ];
  }

  void drop() {
    _turn++;
    _count++;
    picked = null;
    sent = const [];
    checked = null;
    failure = '';
    reading = counting = known = false;
    notifyListeners();
  }

  void _fail(String text) {
    failure = text;
    reading = false;
    notifyListeners();
  }

  /// 挑一個檔案。[onPicked] 在真的挑了之後呼叫，這時舊的結果才收起來。
  Future<void> choose({VoidCallback? onPicked}) async {
    // 這裡不加一：連按兩下時，第二下不能讓第一個視窗挑的檔案作廢。
    final turn = _turn;
    final PickedFile? file;
    try {
      file = await FileExchange.instance.pick(extensions: _extensions);
    } catch (error) {
      if (turn == _turn) _fail(plainError(error));
      return;
    }
    if (file == null) return;
    try {
      if (turn != _turn) return;
      drop();
      onPicked?.call();
      await _read(file, ++_turn);
    } finally {
      await file.discard();
    }
  }

  Future<void> _read(PickedFile file, int turn) async {
    if (!hasExtension(file.name, _extensions)) {
      return _fail(trKey('uiAppTransferNotCsv'));
    }
    if (file.size > maxBytes) {
      return _fail(trKey('featuresDataTransferMessagesImportTooLarge'));
    }
    reading = true;
    notifyListeners();
    final CsvFile csv;
    try {
      if (file.size <= _small) {
        csv = _parse(file.file.readAsBytesSync());
      } else {
        final path = file.file;
        csv = await Isolate.run(() => _parse(path.readAsBytesSync()));
      }
    } catch (_) {
      if (turn == _turn) _fail(trKey('uiTransferImportUnreadable'));
      return;
    }
    if (turn != _turn) return;
    // 引號沒有關好時，後面幾列已經併成一格，分不清楚有幾筆，不能只匯入一部分還說成功。
    if (csv.broken > 0) {
      return _fail(trKey('uiTransferImportOpenQuote', {'row': csv.broken}));
    }
    final (:rows, :fileRows) = sendable(csv);
    if (rows.isEmpty) return _fail(trKey('uiTransferImportEmpty'));
    if (rows.length > maxRows) {
      return _fail(trKey('featuresDataTransferMessagesImportTooLarge'));
    }
    reading = false;
    picked = (name: file.name, csv: csv, rows: rows, fileRows: fileRows);
    setKind(guessModule(csv.names));
  }

  static CsvFile _parse(Uint8List bytes) => readCsv(decodeText(bytes));

  void setKind(TransferKind next) {
    kind = next;
    mapping = guessMapping(module, picked!.csv.names);
    _map();
  }

  void setField(String key, String from) {
    mapping = {...mapping, key: from};
    _map();
  }

  void _map() {
    sent = ready ? mapRows(module, picked!.rows, mapping) : const [];
    count();
  }

  /// 和帳上現在的比。讀不到時不寫略過幾筆，送出後伺服器一樣會檢查。
  Future<void> count() async {
    final turn = ++_count;
    known = false;
    counting = sent.isNotEmpty && !kind.stock;
    checked = sent.isEmpty ? null : _check(null);
    notifyListeners();
    if (!counting) return;
    BookedData? ledger;
    try {
      ledger = await _api.inLedger(ledgerId, _readLedger);
    } catch (_) {
      // 讀不到還是可以匯入。
    }
    if (turn != _count) return;
    counting = false;
    if (ledger != null) {
      known = kind != TransferKind.transactions || ledger.transactions != null;
      checked = _check(ledger);
    }
    notifyListeners();
  }

  Future<BookedData> _readLedger() async {
    final (accounts, categories, booked) = await (
      _api.accounts(),
      _api.categories(),
      _booked(),
    ).wait;
    return BookedData(
      accounts: accounts.whereType<Map>().toList(),
      categories: categories.whereType<Map>().toList(),
      transactions: booked,
    );
  }

  /// 檔案的期間裡帳上已經有的交易。讀不到、太多，或這個檔案不是交易時是 null。
  Future<List<Map>?> _booked() async {
    if (kind != TransferKind.transactions) return null;
    final dates = [
      for (final row in sent) validDate(readField(module, row, 'date')),
    ].where((date) => date.isNotEmpty);
    if (dates.isEmpty) return const [];
    try {
      return await _api.bookedBetween(
        dates.reduce((a, b) => a.compareTo(b) < 0 ? a : b),
        dates.reduce((a, b) => a.compareTo(b) > 0 ? a : b),
      );
    } catch (_) {
      return null;
    }
  }

  /// 還不知道帳上有什麼時，不能說會多建立哪些帳戶與分類。
  Checked _check(BookedData? ledger) {
    final seen = checkRows(module, sent, ledger ?? const BookedData());
    return withFileRows(
      ledger != null
          ? seen
          : Checked(
              fresh: seen.fresh,
              skipped: seen.skipped,
              problems: seen.problems,
            ),
      picked!.fileRows,
      picked!.csv.extra,
    );
  }
}
