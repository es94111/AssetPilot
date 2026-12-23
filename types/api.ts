// API 回應的型別。伺服器在 server/（Go），欄位要和 asset_openapi.yaml 相同。
import type { DashboardLayoutPreference } from '../lib/dashboardPreferences';
import type { ReportRateSource } from '../lib/reportCurrency';
import type { GoalReminder } from '../lib/savingsGoal';

// ── 儀表板 ──

export interface DashboardComparisonWindow {
  currentStart: string;
  currentEnd: string;
  previousStart: string;
  previousEnd: string;
  mode: 'monthToDate' | 'fullMonth';
}

export interface DashboardChangeDriver {
  type: 'income' | 'expense';
  categoryId: string | null;
  name: string;
  color: string;
  current: number;
  previous: number;
  delta: number;
  netContribution: number;
  isNew: boolean;
}

export interface ScheduledCashEvent {
  scheduleId: string;
  type: 'income' | 'expense';
  amount: number;
  date: string;
  note: string;
}

export interface ScheduledCashOutlook {
  available: boolean;
  unavailableReason: 'invalidDate' | 'noBankAccounts' | 'noSchedules' | 'noCoveredSchedules' | null;
  today: string;
  windowStart: string | null;
  windowEnd: string | null;
  windowDays: number;
  startingBalance: number;
  scheduledIncome: number;
  scheduledExpense: number;
  projectedClosingBalance: number;
  lowestProjectedBalance: number;
  lowestBalanceDate: string | null;
  firstShortfallDate: string | null;
  firstShortfallBalance: number | null;
  activeScheduleCount: number;
  includedScheduleCount: number;
  uncoveredScheduleCount: number;
  occurrenceCount: number;
  upcomingEvents: ScheduledCashEvent[];
}

export interface DashboardCategoryNode {
  categoryId: string | null;
  name: string;
  color: string;
  parentId: string;
  parentName: string;
  parentColor: string;
  total: number;
  isOtherGroup: boolean;
}

export interface RecentTransaction {
  id: string;
  user_id: string;
  type: string;
  amount: number;
  currency?: string | null;
  original_amount?: number | null;
  fx_rate?: string | number | null;
  fx_fee?: number | null;
  twd_amount?: number | null;
  date: string;
  category_id?: string | null;
  account_id?: string | null;
  note?: string | null;
  exclude_from_stats?: number | null;
  created_at?: string | number | null;
  updated_at?: string | number | null;
  cat_name?: string | null;
  cat_color?: string | null;
  [key: string]: string | number | null | undefined;
}

export interface DashboardResponse {
  yearMonth: string;
  income: number;
  expense: number;
  net: number;
  todayExpense: number;
  bankBalance: number;
  stockMarketValue: number;
  dataStatus: {
    generatedAt: number;
    unpricedHoldingCount: number;
  };
  attention: {
    recurringNeedsAttentionCount: number;
    uncategorizedTransactionCount: number;
    uncategorizedAmount: number;
  };
  goalReminders: GoalReminder[];
  preferences: {
    layout: DashboardLayoutPreference;
    updatedAt: number;
  };
  comparison: {
    available: boolean;
    currentTransactionCount: number;
    previousTransactionCount: number;
    window: DashboardComparisonWindow | null;
    current: { income: number; expense: number; net: number };
    previous: { income: number; expense: number; net: number } | null;
    delta: { income: number; expense: number; net: number } | null;
    drivers: DashboardChangeDriver[];
  };
  portfolioHealth: {
    available: boolean;
    unavailableReason: 'noHoldings' | 'missingPrices' | 'mixedCurrencies' | null;
    currency: string | null;
    marketValue: number;
    totalCost: number;
    unrealizedGrossPL: number;
    costReturnRate: number | null;
    pricedHoldingCount: number;
    holdingCount: number;
    largestHolding: {
      name: string;
      symbol: string;
      marketValue: number;
      share: number;
    } | null;
  };
  cashOutlook: ScheduledCashOutlook;
  catBreakdown: DashboardCategoryNode[];
  incomeCatBreakdown: DashboardCategoryNode[];
  recent: RecentTransaction[];
}

// ── 登入頁 ──

export interface WebLoginConfig {
  googleClientId: string | null;
  googleCodeFlow: boolean;
  turnstileSiteKey: string | null;
}

// ── 行事曆 ──

export type CalendarEventKind = 'transaction' | 'dividend' | 'recurring';

export interface CalendarEvent {
  id: string;
  date: string;
  kind: CalendarEventKind;
  type: string;
  note: string;
  amount?: number;
  currency?: string;
  categoryName?: string | null;
  accountName?: string | null;
  stockSymbol?: string | null;
  stockName?: string | null;
  cashDividend?: number;
  stockDividendShares?: number;
  frequency?: string;
}

// ── 滿月資訊版 ──

export type BoardTone = "asset" | "income" | "debt" | "investment" | "expense";

export type BoardRow = {
  group: string;
  item: string;
  values: number[];
  tone?: BoardTone;
};

export type BoardSection = {
  title: string;
  totalLabel: string;
  totalMode: "change" | "sum";
  tone: BoardTone;
  rows: BoardRow[];
};

export type FullMoonInfoBoardData = {
  year: number;
  visibleThroughMonthIndex: number;
  sections: BoardSection[];
  hasRecordedData: boolean;
};

// ── 報表 ──

export interface ReportRateInfo {
  baseCurrency: string;
  /** 1 單位基準幣別值多少 TWD；基準幣別為 TWD 時固定為 1。 */
  rateToBase: string;
  source: ReportRateSource;
  /** 匯率來源的更新時間（ISO 8601 UTC，毫秒精度）；系統預設值／identity 無來源時間戳時為 null。 */
  fetchedAt: string | null;
}

// ── 銀行對帳 ──

/** 日期格式；`auto` 依序嘗試所有支援格式。 */
export type ReconciliationDateFormat =
  | 'auto'
  | 'YYYY-MM-DD'
  | 'YYYY/MM/DD'
  | 'YYYYMMDD'
  | 'MM/DD/YYYY'
  | 'DD/MM/YYYY'
  | 'DD-MM-YYYY'
  | 'YYYY年MM月DD日';

/**
 * 金額正負號語意：
 * - `signed`（預設，銀行對帳單）：負值為支出（debit）、正值為收入（credit）。
 * - `credit_card`（信用卡帳單）：正值為消費（debit）、負值為退款（credit）。
 */
export type ReconciliationAmountSign = 'signed' | 'credit_card';

/** 欄位對應 profile：描述來源 CSV 每個語意欄位對應的標題名稱。 */
export interface ReconciliationCsvProfile {
  /** 欄位分隔符，預設 `,`。 */
  delimiter?: string;
  /** 第一列是否為標題列，預設 true。 */
  hasHeader?: boolean;
  /** 略過的前導資料列數（不含標題列），預設 0。 */
  skipRows?: number;
  /** 日期格式，預設 `auto`。 */
  dateFormat?: ReconciliationDateFormat;
  /** 金額正負號語意，預設 `signed`。 */
  amountSign?: ReconciliationAmountSign;
  /** 語意欄位 → 來源標題名稱。 */
  columns: {
    /** 日期欄（必填）。 */
    date: string;
    /** 金額欄；與 `debit`／`credit` 二選一。 */
    amount?: string;
    /** 借方（支出）金額欄；與 `amount` 二選一。 */
    debit?: string;
    /** 貸方（收入）金額欄；與 `amount` 二選一。 */
    credit?: string;
    /** 摘要欄。 */
    description?: string;
    /** 銀行／券商端唯一識別碼欄（選填，缺少時由內容推導）。 */
    fitid?: string;
    /** 帳戶欄（選填）。 */
    account?: string;
  };
}

/** 差異類型。 */
export type ReconciliationDiffKind = 'ledger_only' | 'statement_only' | 'amount_mismatch';

// ── 發票 ──

export type InvoiceAllocationMethod = 'proportional' | 'manual';

export type InvoiceBindingStatus = 'unlinked' | 'linked';

export type InvoiceMatchReason = 'no_match' | 'multiple_matches' | 'released' | 'pending' | 'fully_covered';

export type InvoiceAllocationStatus = 'unlinked' | 'no_items' | 'pending' | 'ready';

export type LinkedInvoiceSummary = {
  id: string;
  invoiceNumber: string;
  sellerName: string;
};

export interface InvoiceSummary {
  id: string;
  invoiceNumber: string;
  issueDate: string;
  issuedAt: string;
  period: string;
  sellerName: string;
  sellerId: string;
  currency: 'TWD';
  invoiceTotal: number;
  transactionId: string | null;
  paidAmount: number | null;
  voucherAmount: number | null;
  fullyVoucherCovered: boolean;
  bindingStatus: InvoiceBindingStatus;
  matchReason: InvoiceMatchReason | null;
  allocationMethod: InvoiceAllocationMethod;
}

export interface InvoiceDetail extends InvoiceSummary {
  allocationStatus: InvoiceAllocationStatus;
  unallocatedAmount: number;
  items: {
    id: string;
    name: string;
    quantity: string | null;
    unitPrice: string | null;
    subtotal: string | null;
    adjustedSubtotal: string | null;
    categoryId: string | null;
    manualAmount: number | null;
    netAmount: number | null;
  }[];
}

export interface InvoiceList {
  invoices: InvoiceSummary[];
  counts: { total: number; linked: number; unlinked: number };
  page: number;
  limit: number;
}

export interface InvoiceCandidate {
  id: string;
  date: string;
  amount: number;
  note: string;
  accountName: string;
}
