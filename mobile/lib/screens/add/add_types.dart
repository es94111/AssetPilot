/// 這次要做的事，決定標題、底色與存檔方式。
enum AddMode { create, edit, notification }

/// 按下存好時缺了什麼，畫面在那個位置提示。
enum AddProblem {
  amount,
  currency,
  rate,
  category,
  account,
  toAccount,
  sameAccount,
  crossCurrency,
  date,
}

/// 進入時帶來的內容，來自小工具、Siri、捷徑或長按＋。
class AddPrefill {
  const AddPrefill({
    this.type,
    this.shortcut,
    this.amount,
    this.account,
    this.category,
    this.date,
  });

  final String? type;
  final String? shortcut;
  final String? amount;
  final String? account;
  final String? category;

  /// 從行事曆點某一天進來時，記在那天。
  final DateTime? date;

  bool get named => [
    shortcut,
    account,
    category,
  ].any((text) => text != null && text.trim().isNotEmpty);
}
