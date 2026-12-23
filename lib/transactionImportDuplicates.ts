// 匯入交易時略過帳本裡已經有的。對應 Go 的 server/internal/imports/duplicates.go，兩邊要一起改。
import { makeTxHash } from "./auditHelpers";
import type { CategoryNames } from "./transactionImportCategories";

type Row = Record<string, string | number | null>;

export interface ImportedContent {
  date: string;
  dbType: string;
  catId: string;
  /** 另一種收支類型的同名分類。舊版匯入時不看收支類型，可能掛在那裡。 */
  otherCatId: string;
  amt: number;
  /** 檔案裡的金額。修正前匯入的外幣交易，amount 存的是原幣金額。 */
  fileAmount: number;
  accId: string;
  note: string;
  transferToAccountId: string;
  /** 「手續費原交易」，不是手續費時是空字串。 */
  feeOf: string;
}

/** 不看備註前後的空白與換行的寫法，網頁讀取檔案時會去掉。 */
export const contentKey = (date: string, type: string, categoryId: string, amount: number | string, accountId: string, note: string) =>
  makeTxHash(date, type, categoryId, amount, accountId, note.replace(/\r\n?/g, "\n").trim());
/** detail 是轉入帳戶，或手續費的原交易。 */
const exactKey = (content: string, detail: string) => content + "\x01" + detail;

/**
 * 記下帳本裡每種內容各有幾筆。內容相同的交易可以有好幾筆，例如同一天買了兩杯一樣的咖啡，
 * 所以用次數扣，不能只看有沒有。
 */
export class ImportDuplicates {
  private readonly count = new Map<string, number>();
  /** 另外比對轉帳的另一個帳戶、手續費的原交易。只有內容相同的有好幾筆時才需要，用來決定略過哪一筆。 */
  private readonly exact = new Map<string, number>();

  /** 帳本的分類與帳戶換成匯入時會找到的那一個，同名的才不會當成不同。已經不在的在匯出檔裡是空白。 */
  constructor(transactions: Row[], private readonly categories: CategoryNames, private readonly accountOf: (id: string) => string) {
    for (const t of transactions) {
      const key = contentKey(String(t.date), String(t.type), categories.canonical(String(t.category_id || "")), t.amount ?? "",
        accountOf(String(t.account_id || "")), String(t.note || ""));
      add(this.count, key, 1);
      if (t.transfer_to_account_id) add(this.exact, exactKey(key, accountOf(String(t.transfer_to_account_id))), 1);
    }
  }

  /** 帳本裡的手續費與它們的原交易。檔案裡有手續費時才需要。 */
  addFees(fees: Row[], purchaseKey: (currency: string, original: number) => string): void {
    for (const t of fees) {
      const key = contentKey(String(t.date), "expense", this.categories.canonical(String(t.category_id || "")), t.amount ?? "",
        this.accountOf(String(t.account_id || "")), String(t.note || ""));
      add(this.exact, exactKey(key, purchaseKey(String(t.currency || "TWD"), Number(t.original_amount) || Number(t.main_amount))), 1);
    }
  }

  has(key: string): boolean {
    return (this.count.get(key) || 0) > 0;
  }

  /** 拿掉帳本裡已經有的，剩下的才要寫入。檔案裡重複幾次，就扣掉帳本已有的次數。 */
  drop<T extends ImportedContent>(rows: T[]): T[] {
    const contents = rows.map((r) => {
      const keys = [contentKey(r.date, r.dbType, r.catId, r.amt, r.accId, r.note)];
      if (r.fileAmount !== r.amt) keys.push(contentKey(r.date, r.dbType, r.catId, r.fileAmount, r.accId, r.note));
      if (r.otherCatId) keys.push(contentKey(r.date, r.dbType, r.otherCatId, r.amt, r.accId, r.note));
      return keys;
    });
    const found = new Set<T>();
    rows.forEach((row, i) => {
      const detail = row.transferToAccountId || row.feeOf;
      if (!detail) return;
      const key = contents[i].find((k) => this.has(k) && (this.exact.get(exactKey(k, detail)) || 0) > 0);
      if (key === undefined) return;
      add(this.exact, exactKey(key, detail), -1);
      add(this.count, key, -1);
      found.add(row);
    });
    rows.forEach((row, i) => {
      const key = found.has(row) ? undefined : contents[i].find((k) => this.has(k));
      if (key === undefined) return;
      add(this.count, key, -1);
      found.add(row);
    });
    return rows.filter((row) => !found.has(row));
  }
}

function add(map: Map<string, number>, key: string, n: number): void {
  map.set(key, (map.get(key) || 0) + n);
}
