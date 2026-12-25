import '../../models.dart';

/// 按下存好之後的結果。
sealed class SaveResult {
  const SaveResult();
}

/// 已經在帳上。
class SavePosted extends SaveResult {
  const SavePosted(this.record, {this.notices = const []});

  final PostedRecord record;

  /// 交易以外沒做成的事，例如照片沒有上傳。
  final List<String> notices;
}

/// 改成離線草稿，要由使用者之後確認才入帳。
class SaveDrafted extends SaveResult {
  const SaveDrafted(this.message, {this.warn = false});

  final String message;
  final bool warn;
}

/// 沒有存成，內容留在畫面上。[calm] 是內容已經保留、稍後再試就好。
class SaveFailed extends SaveResult {
  const SaveFailed(this.message, {this.calm = false});

  final String message;
  final bool calm;
}

/// 編輯的這筆剛才在別的地方改過，[latest] 是現在的內容。由使用者決定留哪一個。
class SaveConflict extends SaveResult {
  const SaveConflict(this.latest);

  final Txn latest;
}

/// 剛記好的一筆，用來寫提示與復原。
class PostedRecord {
  const PostedRecord({
    required this.id,
    required this.ledgerId,
    required this.type,
    required this.title,
    required this.amount,
    required this.currency,
    required this.date,
    required this.counted,
    this.twd,
  });

  /// 伺服器沒有回傳時是空字串，那就不能復原。
  final String id;
  final String ledgerId;
  final String type;
  final String title;
  final num amount;
  final String currency;
  final String date;

  /// 計入統計。
  final bool counted;

  /// 約當台幣，含手續費。不知道時是 null。
  final num? twd;
}

/// 復原的結果。
enum UndoResult { done, gone, otherLedger, failed }
