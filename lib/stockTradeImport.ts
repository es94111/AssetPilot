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
