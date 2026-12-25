import type { LinkedInvoiceSummary } from '@/types/api';

export type TxTag = { id: string; name: string; color: string; isActive?: boolean };

/** GET /api/transactions 的一列，只列出畫面用得到的欄位。 */
export type Tx = {
  id: string;
  type: 'income' | 'expense' | 'transfer_in' | 'transfer_out';
  /** YYYY-MM-DD */
  date: string;
  /** 台幣金額，永遠是正數。 */
  amount: number;
  currency?: string;
  /** 原幣金額。舊交易沒有記時，伺服器會填成台幣金額，要分辨就看 original_amount。 */
  originalAmount?: number;
  original_amount?: number | null;
  fxRate?: string;
  fxFee?: number;
  categoryId?: string | null;
  accountId?: string | null;
  /** 轉帳另一邊的帳戶。 */
  toAccountId?: string | null;
  note?: string;
  tags?: TxTag[];
  attachmentCount?: number;
  linkedInvoice?: LinkedInvoiceSummary | null;
  excludeFromStats?: boolean;
  /** 自動產生的國外刷卡手續費，linkedId 是原交易。 */
  isFxFee?: boolean;
  linkedId?: string;
  aiCreated?: boolean;
  noteAiModified?: boolean;
  repaymentSummaryId?: string;
  sourceRecurringName?: string | null;
  /** 只有報表的分類明細才有：發票拆到這個分類的金額。 */
  reportCategoryAmount?: number;
  updatedAt?: number;
};

export type Account = { id: string; name: string; currency?: string };
export type Category = { id: string; name: string; type: 'income' | 'expense'; parentId?: string | null; color?: string | null };
export type Tag = TxTag & { isActive: boolean };

export type Meta = { accounts: Account[]; categories: Category[]; tags: Tag[] };

export const isTransfer = (tx: Pick<Tx, 'type'>) => tx.type === 'transfer_in' || tx.type === 'transfer_out';
export const moneyKind = (tx: Pick<Tx, 'type'>) => (isTransfer(tx) ? 'transfer' : tx.type === 'income' ? 'income' : 'expense');
export const isForeign = (tx: Tx) => !!tx.currency && tx.currency !== 'TWD' && Number(tx.original_amount) > 0;

export type Names = {
  /** 清單的主行：店名或備註，沒有就用分類。 */
  title: string;
  category: string;
  parent: string;
  color?: string | null;
  account: string;
  /** 清單的次行：分類與帳戶；轉帳是「轉帳 · 備註」。 */
  detail: string;
  /** 轉帳從哪個帳戶到哪個帳戶。 */
  sides?: { from: string; to: string };
};

type Words = { transfer: string; uncategorized: string; noAccount: string };

/** 把 id 換成看得懂的名稱。帳戶與分類還沒讀到時先留白，不要寫成「未分類」。 */
export function createNamer(meta: Meta | null, words: Words) {
  const accounts = new Map(meta?.accounts.map((account) => [account.id, account.name]));
  const categories = new Map(meta?.categories.map((category) => [category.id, category]));
  const accountName = (id?: string | null) => (id && accounts.get(id)) || (meta ? words.noAccount : '');
  return (tx: Tx): Names => {
    const note = tx.note?.trim() ?? '';
    if (isTransfer(tx)) {
      // 轉入那一筆記的是「自己、對方」，一律換成「從、到」，兩邊看起來才是同一筆。
      const [from, to] = (tx.type === 'transfer_out' ? [tx.accountId, tx.toAccountId] : [tx.toAccountId, tx.accountId]).map(accountName);
      const route = meta ? `${from} → ${to}` : words.transfer;
      return { title: route, category: words.transfer, parent: '', account: route, detail: note ? `${words.transfer} · ${note}` : words.transfer, sides: { from, to } };
    }
    const found = tx.categoryId ? categories.get(tx.categoryId) : undefined;
    const category = found?.name ?? (meta ? words.uncategorized : '');
    const title = note || category;
    const account = accountName(tx.accountId);
    return {
      title, category, parent: (found?.parentId && categories.get(found.parentId)?.name) || '',
      color: found?.color, account, detail: [category !== title && category, account].filter(Boolean).join(' · '),
    };
  };
}

export type CategoryGroup = { parent: Category; children: Category[] };

/** 依父分類分組，順序和設定的相同。沒有子分類的自己一組。 */
export function groupCategories(categories: readonly Category[], kind?: Category['type']): CategoryGroup[] {
  return categories
    .filter((category) => !category.parentId && (!kind || category.type === kind))
    .map((parent) => ({ parent, children: categories.filter((child) => child.parentId === parent.id) }));
}

/**
 * 打開的是哪一列。清單把一筆轉帳合併成轉出那一列，網址指向轉入那一筆時也要認得。
 */
export const findRow = (rows: readonly Tx[], id: string | null) => (id
  ? rows.find((tx) => tx.id === id) ?? rows.find((tx) => isTransfer(tx) && tx.linkedId === id)
  : undefined);

/** 選取的合計：收入減支出，轉帳不算。 */
export function netOf(rows: Iterable<Tx>) {
  let net = 0;
  for (const tx of rows) {
    if (tx.type === 'income') net += Number(tx.amount) || 0;
    if (tx.type === 'expense') net -= Number(tx.amount) || 0;
  }
  return net;
}
