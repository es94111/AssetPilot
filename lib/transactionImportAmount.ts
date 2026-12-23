// 匯入一般交易時的台幣金額。對應 Go 的 server/internal/imports/transactions_parse.go，
// 共用的測試案例在 server/testdata/cases/import-twd.mjs。
import { computeTwdAmount } from "./moneyDecimal";

/**
 * 檔案沒有填台幣金額時，算出這筆交易的台幣金額。
 *
 * 交易的 amount 與 twd_amount 都是台幣，原幣金額另外存在 original_amount。所以檔案的「金額」通常已經是台幣。
 * 例外是外幣交易只寫了原幣金額（沒有原始金額，或原始金額和金額相同），這時要乘上匯率。
 * 匯率是 1（包括沒有填）時無法換算，照原金額。
 */
export function importedTwdAmount(row: {
  amount: number;
  originalAmount: number;
  currency: string;
  fxRate: number;
}): number {
  const foreignOnly =
    row.currency.toUpperCase() !== "TWD" && row.originalAmount === row.amount && row.fxRate !== 1;
  return foreignOnly ? computeTwdAmount(row.amount, String(row.fxRate), 0) : row.amount;
}
