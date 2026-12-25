import '../../models.dart';
import '../transactions/tx_refs.dart';

/// 明細裡自己讀取的一塊。重新讀取失敗時留著上次的內容。
class AccountSection<T> {
  T? data;
  bool loading = true;
  bool failed = false;

  void finish(T? next, {required bool failed}) {
    loading = false;
    this.failed = failed;
    if (!failed) data = next;
  }
}

class AccountSections {
  final history = AccountSection<AccountHistory>();
  final recent = AccountSection<List<Txn>>();
  final cycles = AccountSection<List<StatementCycle>>();

  /// 走勢讀不到時整塊不顯示，不算失敗。
  bool get failed => recent.failed || cycles.failed;
}

/// 每個月底的餘額，最後一點是今天。
class AccountHistory {
  AccountHistory.fromJson(Map<String, dynamic> json)
    // 開始記帳以前都是 0，不畫。
    : points = [
        for (final row in (json['points'] as List).whereType<Map>())
          (
            date: DateTime.parse('${row['date']}'),
            balance: row['balance'] as num,
          ),
      ].skipWhile((point) => point.balance == 0).toList();

  final List<({DateTime date, num balance})> points;

  /// 只有一點，或從頭到尾都是 0，畫出來沒有意義。
  bool get worthDrawing => points.length > 1;

  /// 和上個月底比，餘額多了多少。
  num get change =>
      ((points.last.balance - points[points.length - 2].balance) * 100)
          .round() /
      100;
}

/// 只列一個帳戶的交易時用的對照：每一列都是同一個帳戶，不再寫它的名稱。
class OneAccountRefs extends TxRefs {
  OneAccountRefs(TxRefs all)
    : super(accounts: all.accounts, categories: all.categories);

  @override
  String subtitle(Txn tx) {
    final text = super.subtitle(tx);
    final name = accountName(tx.accountId);
    if (tx.isTransfer || !text.endsWith(' · $name')) return text;
    return text.substring(0, text.length - name.length - 3);
  }
}
