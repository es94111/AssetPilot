// 股票交易匯入的判斷規則。對應 Go 的 server/internal/stockfiles/trade_rules.go，兩邊要一起改，
// 共用的測試案例在 server/testdata/cases/import-*.mjs。

// 只列出「現股買進」與「現股賣出」的寫法，大小寫不拘。
// 融資、融券與「沖買／沖賣」的成本或稅率不同，不能當成一般買賣，所以刻意不列。
const BUY_TYPES = new Set([
  "買進", "買入", "買", "現買", "現股買進", "現股買入", "普通買進", "整股買進", "零股買進", "盤後買進", "定期定額買進",
  "buy", "bought", "b",
]);
const SELL_TYPES = new Set([
  "賣出", "賣", "現賣", "現股賣出", "普通賣出", "整股賣出", "零股賣出", "盤後賣出",
  "sell", "sold", "s",
]);

/** 看不懂的類型回傳 null，呼叫端要列入錯誤，不可以猜。 */
export function parseImportedTradeType(value: unknown): "buy" | "sell" | null {
  const type = String(value ?? "").trim().toLowerCase();
  if (BUY_TYPES.has(type)) return "buy";
  if (SELL_TYPES.has(type)) return "sell";
  return null;
}

/** 檔案裡可以沿用的交易識別碼（系統匯出的 32 位十六進位），其他內容當成沒有。 */
export function importedTransactionId(value: unknown): string {
  const id = String(value ?? "").trim();
  return /^[a-f0-9]{32}$/i.test(id) ? id : "";
}

/**
 * 判斷一列是不是已經有的交易。hash 是 makeStockTxHash 的結果，也就是交易的內容。
 *
 * - 有識別碼：識別碼與內容都相同才是同一筆。識別碼沒有人用過，就是新的交易，即使內容和別筆相同。
 * - 沒有識別碼，或識別碼已被別的資料用掉（匯入時會換成新的，之後認不出來）：依筆數比對。
 *   檔案有 2 筆、資料庫有 1 筆，就補 1 筆；重複匯入同一份檔案不會再寫入。
 */
export function createTradeDuplicateCheck(
  existing: Array<{ id: string; hash: string }>,
  fileIds: string[],
  takenIds: string[],
) {
  const key = (id: string, hash: string) => id + "\x01" + hash;
  const inFile = new Set(fileIds);
  const taken = new Set(takenIds);
  const known = new Set<string>();
  const unclaimed = new Map<string, number>(); // 內容 → 還沒有對應到檔案的筆數
  for (const trade of existing) {
    if (inFile.has(trade.id)) known.add(key(trade.id, trade.hash));
    else unclaimed.set(trade.hash, (unclaimed.get(trade.hash) ?? 0) + 1);
  }
  return {
    isDuplicate(id: string, hash: string): boolean {
      if (id && known.has(key(id, hash))) return true;
      if (id && !taken.has(id)) return false;
      const count = unclaimed.get(hash) ?? 0;
      if (count === 0) return false;
      unclaimed.set(hash, count - 1);
      if (id) known.add(key(id, hash));
      return true;
    },
    /** 這一列確定要寫入時呼叫。回傳可以沿用的識別碼，不能沿用時是空字串。 */
    accept(id: string, hash: string): string {
      if (!id) return "";
      known.add(key(id, hash));
      if (taken.has(id)) return "";
      taken.add(id);
      return id;
    },
  };
}
