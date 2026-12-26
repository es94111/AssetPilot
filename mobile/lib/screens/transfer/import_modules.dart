import '../../l10n.dart';

/// 可以匯出、匯入的五種資料。欄位名稱和猜法照網頁的 `importing/modules.ts`。
enum TransferKind {
  transactions,
  accounts,
  categories,
  stockTransactions,
  stockDividends;

  String get label => switch (this) {
    transactions => trKey('featuresDataTransferModulesTransactions'),
    accounts => trKey('featuresDataTransferModulesAccounts'),
    categories => trKey('featuresDataTransferModulesCategories'),
    stockTransactions => trKey('featuresDataTransferModulesStockTransactions'),
    stockDividends => trKey('featuresDataTransferModulesStockDividends'),
  };

  bool get stock => this == stockTransactions || this == stockDividends;
}

class FieldRule {
  FieldRule(
    this.key,
    String zh, {
    List<String> more = const [],
    this.required = false,
    String? like,
  }) : names = [zh, key, ...more],
       like = like == null ? null : RegExp(like, caseSensitive: false);

  final String key;

  /// 伺服器認得的欄位名稱，中文的放第一個，匯出的檔案用的就是它。
  final List<String> names;
  final bool required;

  /// 用來猜別的 App 的欄名。
  final RegExp? like;

  String get title => names.first;

  /// 伺服器同時看到中英文欄名時先讀英文的。
  late final List<String> inOrder = [...names.skip(1), names.first];

  /// 這一欄是金額，預覽時要跟著「隱藏金額」。
  bool get money => const {
    'amount',
    'originalAmount',
    'twdAmount',
    'fxFee',
    'initialBalance',
    'price',
    'fee',
    'tax',
    'cashDividend',
  }.contains(key);
}

class ModuleRule {
  ModuleRule(
    this.kind, {
    required String path,
    required this.action,
    this.dated = false,
    this.progress = false,
    required this.fields,
  }) : exportPath = '/api/$path/export',
       importPath = '/api/$path/import';

  final TransferKind kind;
  final String exportPath, importPath;

  /// 伺服器的操作紀錄裡，這種匯入叫什麼。
  final String action;

  /// 匯出時可以選期間。
  final bool dated;

  /// 匯入時查得到做到哪裡。
  final bool progress;
  final List<FieldRule> fields;

  FieldRule field(String key) => _byKey[key]!;
  late final _byKey = {for (final field in fields) field.key: field};
}

final List<ModuleRule> transferModules = [
  ModuleRule(
    TransferKind.transactions,
    path: 'transactions',
    action: 'import_transactions',
    dated: true,
    progress: true,
    fields: [
      FieldRule(
        'date',
        '日期',
        required: true,
        like: '日期|交易日|消費日|記帳日|date|時間|time',
      ),
      FieldRule('type', '類型', required: true, like: '類型|收支|type'),
      FieldRule('amount', '金額', required: true, like: '金額|amount|花費|價格'),
      FieldRule('category', '分類', like: '分類|類別|category'),
      FieldRule('account', '帳戶', like: '帳戶|付款方式|錢包|account|wallet'),
      FieldRule('note', '備註', like: '備註|說明|摘要|描述|商家|note|memo|description'),
      FieldRule(
        'transferToAccount',
        '轉入帳戶',
        more: ['transfer_to_account'],
        like: '轉入',
      ),
      FieldRule('currency', '幣別', like: '幣別|幣種|currency'),
      FieldRule('originalAmount', '原始金額', more: ['original_amount']),
      FieldRule('fxRate', '匯率', more: ['fx_rate']),
      FieldRule('twdAmount', '台幣金額', more: ['twd_amount']),
      FieldRule('fxFee', '匯兌手續費', more: ['fx_fee']),
      FieldRule('excludeFromStats', '排除統計', more: ['exclude_from_stats']),
      FieldRule('tags', '標籤', like: '標籤|tags?'),
      FieldRule('feeOf', '手續費原交易', more: ['fee_of']),
    ],
  ),
  ModuleRule(
    TransferKind.accounts,
    path: 'accounts',
    action: 'import_accounts',
    progress: true,
    fields: [
      FieldRule('name', '帳戶名稱', required: true, like: '帳戶|名稱|account|name'),
      FieldRule('category', '類別'),
      FieldRule('accountType', '帳戶類型', more: ['account_type']),
      FieldRule(
        'initialBalance',
        '初始餘額',
        more: ['initial_balance'],
        like: '餘額|balance',
      ),
      FieldRule('currency', '幣別', like: '幣別|幣種|currency'),
      FieldRule('icon', '圖示'),
      FieldRule('excludeFromTotal', '排除總資產', more: ['exclude_from_total']),
      FieldRule('linkedBankName', '連結銀行帳戶', more: ['linked_bank_name']),
      FieldRule('overseasFeeRate', '海外手續費率', more: ['overseas_fee_rate']),
      FieldRule('note', '備註'),
      FieldRule('inactive', '停用'),
      FieldRule('statementClosingDay', '結帳日', more: ['statement_closing_day']),
    ],
  ),
  ModuleRule(
    TransferKind.categories,
    path: 'categories',
    action: 'import_categories',
    progress: true,
    fields: [
      FieldRule('type', '類型', required: true, like: '類型|收支|type'),
      FieldRule('name', '分類名稱', required: true, like: '分類|名稱|category|name'),
      FieldRule('parent', '上層分類', like: '上層|父'),
      FieldRule('color', '顏色'),
    ],
  ),
  ModuleRule(
    TransferKind.stockTransactions,
    path: 'stock-transactions',
    action: 'import_stock_transactions',
    dated: true,
    fields: [
      FieldRule('date', '日期', required: true, like: '日期|交易日|成交日|發放日|date'),
      FieldRule('symbol', '股票代號', required: true, like: '代號|代碼|symbol|ticker'),
      FieldRule('type', '類型', required: true, like: '類型|買賣|type'),
      FieldRule('shares', '股數', required: true, like: '股數|數量|shares|quantity'),
      FieldRule('price', '成交價', required: true, like: '成交價|價格|單價|price'),
      FieldRule('name', '股票名稱', like: '股票名稱|名稱|name'),
      FieldRule('market', '市場'),
      FieldRule('fee', '手續費', like: '手續費|fee'),
      FieldRule('tax', '交易稅', like: '交易稅|tax'),
      FieldRule('accountName', '帳戶'),
      FieldRule('note', '備註'),
    ],
  ),
  ModuleRule(
    TransferKind.stockDividends,
    path: 'stock-dividends',
    action: 'import_stock_dividends',
    dated: true,
    fields: [
      FieldRule('date', '日期', required: true, like: '日期|交易日|成交日|發放日|date'),
      FieldRule('symbol', '股票代號', required: true, like: '代號|代碼|symbol|ticker'),
      FieldRule('cashDividend', '現金股利', like: '現金|cash'),
      FieldRule('stockDividend', '股票股利', like: '配股|stock div'),
      FieldRule('name', '股票名稱', like: '股票名稱|名稱|name'),
      FieldRule('market', '市場'),
      FieldRule('accountName', '帳戶'),
      FieldRule('note', '備註'),
    ],
  ),
];

ModuleRule moduleOf(TransferKind kind) =>
    transferModules.firstWhere((module) => module.kind == kind);
