import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';

/// 帳戶與分類的對照，把交易裡的識別碼換成看得懂的名稱。
class TxRefs {
  TxRefs({required this.accounts, required this.categories})
    : _accounts = {for (final item in accounts) item.id: item},
      _categories = {for (final item in categories) item.id: item};

  final List<Account> accounts;
  final List<Category> categories;
  final Map<String, Account> _accounts;
  final Map<String, Category> _categories;

  static final empty = TxRefs(accounts: const [], categories: const []);

  static Future<TxRefs> load() async {
    final api = ApiClient.instance;
    final (accounts, categories) = await (
      api.accounts(),
      api.categories(),
    ).wait;
    return TxRefs(
      accounts: [
        for (final item in accounts)
          Account.fromJson((item as Map).cast<String, dynamic>()),
      ],
      categories: [
        for (final item in categories)
          Category.fromJson((item as Map).cast<String, dynamic>()),
      ],
    );
  }

  Category? category(String id) => _categories[id];

  Account? account(String id) => _accounts[id];

  String accountName(String id) => _accounts[id]?.name ?? '';

  Category? parentOf(Category item) => _categories[item.parentId];

  /// 某一種收支的父分類，照伺服器的順序。
  List<Category> parents(String kind) => [
    for (final item in categories)
      if (item.isParent && item.type == kind) item,
  ];

  List<Category> children(Category parent) => [
    for (final item in categories)
      if (item.parentId == parent.id) item,
  ];

  /// `餐飲 › 午餐`；沒有上層時只有名稱。找不到時是空字串。
  String categoryPath(String id) {
    final item = _categories[id];
    if (item == null) return '';
    final parent = parentOf(item);
    return parent == null ? item.name : '${parent.name} › ${item.name}';
  }

  String categoryLeaf(Txn tx) {
    final item = _categories[tx.categoryId];
    if (item != null) return item.name;
    final name = tx.catName ?? '';
    return name.isEmpty ? trKey('dashboardUncategorized') : name;
  }

  /// 轉帳的兩邊。轉入那一筆記的是「自己、對方」，這裡一律換成「從、到」。
  ({String from, String to}) transferSides(Txn tx) {
    String name(String id) {
      final found = accountName(id);
      return found.isEmpty ? trKey('uiAppTxUnknownAccount') : found;
    }

    final own = name(tx.accountId), other = name(tx.toAccountId);
    return tx.type == 'transfer_in'
        ? (from: other, to: own)
        : (from: own, to: other);
  }

  /// 清單的主行。
  String title(Txn tx) {
    if (tx.isTransfer) {
      final sides = transferSides(tx);
      return '${sides.from} → ${sides.to}';
    }
    if (tx.isFxFee) return trKey('featuresTransactionsFxFee');
    final note = tx.note.trim();
    return note.isEmpty ? categoryLeaf(tx) : note;
  }

  /// 清單的次行。
  String subtitle(Txn tx) {
    if (tx.isTransfer) {
      final note = tx.note.trim();
      return note.isEmpty
          ? trKey('featuresTransactionsTransfer')
          : '${trKey('featuresTransactionsTransfer')} · $note';
    }
    final item = _categories[tx.categoryId];
    final parent = item == null ? null : parentOf(item);
    // 主行已經寫了分類名稱時，這裡改寫它的大類，不重複。
    final leaf = categoryLeaf(tx);
    final category = tx.isFxFee
        ? ''
        : title(tx) == leaf
        ? parent?.name ?? ''
        : leaf;
    return [
      category,
      accountName(tx.accountId),
    ].where((part) => part.isNotEmpty).join(' · ');
  }
}

ApFlow txFlow(Txn tx) => tx.isTransfer
    ? ApFlow.transfer
    : tx.type == 'income'
    ? ApFlow.income
    : ApFlow.expense;

/// 有記下外幣金額的交易。金額顯示原本的幣別，台幣放在下面。
bool txIsForeign(Txn tx) =>
    tx.currency.toUpperCase() != 'TWD' && tx.hasRecordedOriginalAmount;

/// 對這筆所屬的帳戶來說是進是出：支出與轉出是負的。
num txSigned(Txn tx, num amount) =>
    tx.type == 'income' || tx.type == 'transfer_in' ? amount : -amount;

/// 同一筆，或是同一組的另一邊：轉帳的兩邊、手續費與原本那筆。
bool txSameGroup(Txn a, Txn b) =>
    a.id == b.id || (a.linkedId.isNotEmpty && a.linkedId == b.id);

/// 交易金額；外幣寫原本的幣別。
class TxAmount extends StatelessWidget {
  const TxAmount(this.tx, {super.key, this.style, this.signed = false});

  final Txn tx;

  /// 只看一個帳戶時，轉帳也寫出正負號。
  final bool signed;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final foreign = txIsForeign(tx);
    final amount = foreign ? tx.originalAmount : tx.amount;
    final currency = foreign ? tx.currency : 'TWD';
    final style = this.style ?? ApType.amountRow;
    if (signed && tx.isTransfer) {
      return ApMoney(
        txSigned(tx, amount),
        sign: ApSign.always,
        currency: currency,
        style: style,
        color: context.ap.text2,
      );
    }
    return ApMoney.flow(amount, txFlow(tx), currency: currency, style: style);
  }
}

/// 「約 NT$2,640」。
class TxAbout extends StatelessWidget {
  const TxAbout(this.amount, {super.key});

  final num amount;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 3,
    children: [
      Text(trKey('uiAppTxAbout')),
      ApMoney(amount.abs(), symbol: true),
    ],
  );
}

/// 交易的圖示方塊。
class TxBadge extends StatelessWidget {
  const TxBadge(this.tx, this.refs, {super.key});

  final Txn tx;
  final TxRefs refs;

  @override
  Widget build(BuildContext context) {
    if (tx.isTransfer) {
      return const ApIconBadge(icon: ApIcons.arrowLeftRight);
    }
    if (tx.isFxFee) return const ApIconBadge(icon: ApIcons.percent);
    final item = refs.category(tx.categoryId);
    return ApCategoryBadge(
      name: item?.name ?? tx.catName ?? '',
      parent: item == null ? '' : refs.parentOf(item)?.name ?? '',
      color: item?.color ?? '',
      kind: tx.type == 'income' ? 'income' : 'expense',
    );
  }
}

IconData txAccountIcon(String category) => switch (category) {
  'credit_card' => ApIcons.creditCard,
  'cash' => ApIcons.wallet,
  'securities' => ApIcons.chartCandlestick,
  _ => ApIcons.landmark,
};
