// lib/twStockTaxRules.ts — 台股證交稅與稅務規則集中管理（單一真實來源）。
//
// 法規依據：證券交易稅條例（全國法規資料庫 pcode=G0340078）
//
//   第 2 條第 1 款：公司發行之股票及表明股票權利之證書或憑證徵千分之三。
//     → 一般股票賣出稅率 = 0.003（3‰），即既有 DEFAULT_STOCK_SETTINGS.sellTaxRateStock。
//
//   第 2 條之 2：自中華民國 106 年 4 月 28 日起至 116 年 12 月 31 日止，同一證券商
//     受託買賣（自 107 年 4 月 28 日起亦含證券商自行買賣），同一帳戶於同一營業日
//     現款買進與現券賣出「同種類同數量」之上市或上櫃股票，於出賣時按每次交易成交
//     價格依「千分之一點五」稅率課徵證券交易稅，不適用第 2 條第 1 款規定。
//     → 現股當沖稅率 = 0.0015（1.5‰），為第 2 條第 1 款稅率之半數。
//
// 註 1：第 2 條之 2 的租稅優惠僅適用於「上市或上櫃股票」且「同種類同數量」，
//       未涵蓋 ETF、權證；本模組據此限制當沖優惠只套用於股票類型（stock）。
// 註 2：條文優惠期間為民國 106 年 4 月 28 日至民國 116 年 12 月 31 日，
//       對應西元 2017-04-28 至 2027-12-31。本模組按交易日期套用期間限制，
//       避免對法定優惠生效日前或屆滿後的交易減稅。

/** 一般股票賣出證交稅率：證券交易稅條例第 2 條第 1 款（千分之三）。 */
export const TW_STOCK_SELL_TAX_RATE = 0.003;

/**
 * 現股當沖賣出證交稅率：證券交易稅條例第 2 條之 2（千分之一點五）。
 * 同一帳戶於同一營業日現款買進與現券賣出同種類同數量上市／上櫃股票時適用。
 */
export const TW_DAY_TRADE_SELL_TAX_RATE = 0.0015;

/** 現股當沖優惠有效期間：證券交易稅條例第 2 條之 2。 */
export const TW_DAY_TRADE_TAX_EFFECTIVE_FROM = "2017-04-28";
export const TW_DAY_TRADE_TAX_EFFECTIVE_UNTIL = "2027-12-31";

/**
 * 當沖優惠折半倍率（相對第 2 條第 1 款稅率）。
 * 集中定義避免各處自行寫死 0.5，並供 UI 文案說明「稅率減半」的法源。
 */
export const TW_DAY_TRADE_TAX_HALF_FACTOR = 0.5;

/** 日期要真實存在，而且在 from 到 until 之間（含頭尾）。 */
function isDateWithin(date: string, from: string, until: string): boolean {
  const value = String(date || "");
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value) || value < from || value > until) return false;
  const parsed = new Date(`${value}T00:00:00.000Z`);
  return !Number.isNaN(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

export function isDayTradeTaxEffective(date: string): boolean {
  return isDateWithin(date, TW_DAY_TRADE_TAX_EFFECTIVE_FROM, TW_DAY_TRADE_TAX_EFFECTIVE_UNTIL);
}

/**
 * 債券 ETF 停徵證券交易稅的期間：證券交易稅條例第 2 條之 1 第 2 項。
 *
 * 現行條文是民國 106 年 1 月 1 日至 115 年 12 月 31 日（2026-12-31）。立法院在 2026-12-22 三讀，
 * 延長 10 年到民國 125 年 12 月 31 日（2036-12-31），寫這段時還在等總統公布。
 * 來源：https://www.cna.com.tw/news/afe/202612220034.aspx、https://udn.com/news/story/7243/9954673
 * 和 server/internal/stocks/fees.go 的常數要一起改。
 */
export const TW_BOND_ETF_TAX_EXEMPT_FROM = "2017-01-01";
export const TW_BOND_ETF_TAX_EXEMPT_UNTIL = "2036-12-31";

/**
 * 債券 ETF 在停徵期間賣出不課證交稅。債券 ETF 的代號結尾是 B，例如 00679B。
 * 槓桿型與反向型不適用停徵，代號結尾是 L 與 R，不會被算進來。
 */
export function isBondEtfTaxExempt(stockType: string, symbol: string, date: string): boolean {
  return (
    stockType === "etf" &&
    String(symbol || "").endsWith("B") &&
    isDateWithin(date, TW_BOND_ETF_TAX_EXEMPT_FROM, TW_BOND_ETF_TAX_EXEMPT_UNTIL)
  );
}

/** 賣出證交稅最低徵收金額（元）。 */
export const TW_STOCK_SELL_TAX_MIN = 1;

/**
 * 可標記為「現股當沖」的股票類型。證券交易稅條例第 2 條之 2 僅適用於
 * 上市／上櫃「股票」，ETF 與權證不適用，故不給予當沖稅率。
 */
export const TW_DAY_TRADE_ELIGIBLE_STOCK_TYPES: ReadonlyArray<string> = [
  "stock",
];

/** 是否允許該標的類型使用現股當沖稅率。 */
export function isDayTradeEligibleStockType(stockType: string): boolean {
  return TW_DAY_TRADE_ELIGIBLE_STOCK_TYPES.includes(String(stockType || "stock"));
}

/**
 * 取得賣出證交稅率。
 *
 * @param stockType 標的類型（stock / etf / warrant）。
 * @param baseRate  該類型的一般（非當沖）稅率，來自使用者股票設定。
 * @param dayTrade  是否為現股當沖交易。
 * @returns 適用稅率（當沖且類型符合時為第 2 條之 2 的 1.5‰）。
 */
export function resolveSellTaxRate(
  stockType: string,
  baseRate: number,
  dayTrade: boolean,
  transactionDate = "",
): number {
  if (
    !dayTrade ||
    !isDayTradeEligibleStockType(stockType) ||
    !isDayTradeTaxEffective(transactionDate)
  ) {
    return baseRate;
  }
  return TW_DAY_TRADE_SELL_TAX_RATE;
}
