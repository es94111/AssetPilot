export type ModuleKey = 'transactions' | 'accounts' | 'categories' | 'stockTransactions' | 'stockDividends';

/** names 是伺服器認得的欄位名稱，中文的放第一個，匯出的檔案用的就是它。like 用來猜別的 App 的欄名。 */
export interface FieldRule { key: string; names: readonly string[]; required?: boolean; like?: RegExp }
export interface ModuleRule { key: ModuleKey; exportUrl: string; importUrl: string; fields: readonly FieldRule[]; /** 匯出時可以選期間 */ dated?: boolean; /** 匯入時查得到進度 */ progress?: boolean }

const f = (key: string, zh: string, more: readonly string[] = [], extra: Partial<FieldRule> = {}): FieldRule => ({ key, names: [zh, key, ...more], ...extra });
const required = true;

export const MODULES: readonly ModuleRule[] = [
  {
    key: 'transactions', exportUrl: '/api/transactions/export', importUrl: '/api/transactions/import', dated: true, progress: true,
    fields: [
      f('date', '日期', [], { required, like: /日期|交易日|消費日|記帳日|date|時間|time/i }), f('type', '類型', [], { required, like: /類型|收支|type/i }), f('amount', '金額', [], { required, like: /金額|amount|花費|價格/i }),
      f('category', '分類', [], { like: /分類|類別|category/i }), f('account', '帳戶', [], { like: /帳戶|付款方式|錢包|account|wallet/i }), f('note', '備註', [], { like: /備註|說明|摘要|描述|商家|note|memo|description/i }),
      f('transferToAccount', '轉入帳戶', ['transfer_to_account'], { like: /轉入/ }), f('currency', '幣別', [], { like: /幣別|幣種|currency/i }), f('originalAmount', '原始金額', ['original_amount']),
      f('fxRate', '匯率', ['fx_rate']), f('twdAmount', '台幣金額', ['twd_amount']), f('fxFee', '匯兌手續費', ['fx_fee']), f('excludeFromStats', '排除統計', ['exclude_from_stats']),
      f('tags', '標籤', [], { like: /標籤|tags?/i }), f('feeOf', '手續費原交易', ['fee_of']),
    ],
  },
  {
    key: 'accounts', exportUrl: '/api/accounts/export', importUrl: '/api/accounts/import', progress: true,
    fields: [
      f('name', '帳戶名稱', [], { required, like: /帳戶|名稱|account|name/i }), f('category', '類別'), f('accountType', '帳戶類型', ['account_type']), f('initialBalance', '初始餘額', ['initial_balance'], { like: /餘額|balance/i }),
      f('currency', '幣別', [], { like: /幣別|幣種|currency/i }), f('icon', '圖示'), f('excludeFromTotal', '排除總資產', ['exclude_from_total']), f('linkedBankName', '連結銀行帳戶', ['linked_bank_name']),
      f('overseasFeeRate', '海外手續費率', ['overseas_fee_rate']), f('note', '備註'), f('inactive', '停用'), f('statementClosingDay', '結帳日', ['statement_closing_day']),
    ],
  },
  {
    key: 'categories', exportUrl: '/api/categories/export', importUrl: '/api/categories/import', progress: true,
    fields: [f('type', '類型', [], { required, like: /類型|收支|type/i }), f('name', '分類名稱', [], { required, like: /分類|名稱|category|name/i }), f('parent', '上層分類', [], { like: /上層|父/ }), f('color', '顏色')],
  },
  {
    key: 'stockTransactions', exportUrl: '/api/stock-transactions/export', importUrl: '/api/stock-transactions/import', dated: true,
    fields: [
      f('date', '日期', [], { required, like: /日期|交易日|成交日|發放日|date/i }), f('symbol', '股票代號', [], { required, like: /代號|代碼|symbol|ticker/i }), f('type', '類型', [], { required, like: /類型|買賣|type/i }),
      f('shares', '股數', [], { required, like: /股數|數量|shares|quantity/i }), f('price', '成交價', [], { required, like: /成交價|價格|單價|price/i }), f('name', '股票名稱', [], { like: /股票名稱|名稱|name/i }),
      f('market', '市場'), f('fee', '手續費', [], { like: /手續費|fee/i }), f('tax', '交易稅', [], { like: /交易稅|tax/i }), f('accountName', '帳戶'), f('note', '備註'),
    ],
  },
  {
    key: 'stockDividends', exportUrl: '/api/stock-dividends/export', importUrl: '/api/stock-dividends/import', dated: true,
    fields: [
      f('date', '日期', [], { required, like: /日期|交易日|成交日|發放日|date/i }), f('symbol', '股票代號', [], { required, like: /代號|代碼|symbol|ticker/i }), f('cashDividend', '現金股利', [], { like: /現金|cash/i }),
      f('stockDividend', '股票股利', [], { like: /配股|stock div/i }), f('name', '股票名稱', [], { like: /股票名稱|名稱|name/i }), f('market', '市場'), f('accountName', '帳戶'), f('note', '備註'),
    ],
  },
];
export const moduleOf = (key: ModuleKey) => MODULES.find((module) => module.key === key)!;

const MONEY = ['amount', 'originalAmount', 'twdAmount', 'fxFee', 'initialBalance', 'price', 'fee', 'tax', 'cashDividend'];
/** 這一欄是金額，預覽時要跟著「隱藏金額」。 */
export const isMoney = (key: string) => MONEY.includes(key);
