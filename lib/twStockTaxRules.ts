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
 * 債券 ETF 停徵證券交易稅：證券交易稅條例第 2 條之 1。
 *
 * 依代號第六碼分辨（證交所與櫃買中心的取號規則）：
 *   B  被動式債券 ETF，例如 00679B。
 *   C  被動式債券 ETF 加掛的外幣受益憑證，例如 00687C 是 00687B 的美元版，是同一檔基金。
 *   D  主動式債券 ETF，例如 00980D。
 *   https://www.twse.com.tw/zh/products/securities/etf/products/bfIncome.html（B、C）
 *   https://www.twse.com.tw/zh/products/securities/etf/products/active-list.html（A、D）
 *   https://www.tpex.org.tw/zh-tw/product/etf/product/serial_active_etf.html（A、D）
 * 槓桿型 L、反向型 R 不適用停徵。平衡型 T、股票型的外幣加掛 K 不是債券 ETF。
 *
 * 期間：現行條文到民國 115 年 12 月 31 日（2026-12-31），只有被動式。立法院 2026-12-22 三讀，
 * 延長到 2036-12-31，並從 2027-01-01 起納入主動式，在那之前主動式照 ETF 稅率課徵。
 *   https://www.cna.com.tw/news/afe/202612220034.aspx、https://udn.com/news/story/7243/9954673
 * 2026-12-24 查詢時總統還沒有公布，公布後要再確認日期與適用範圍。
 *
 * 和 server/internal/stocks/fees.go 的常數要一起改。
 */
export const TW_BOND_ETF_TAX_EXEMPT_FROM = "2017-01-01";
export const TW_ACTIVE_BOND_ETF_TAX_EXEMPT_FROM = "2027-01-01";
export const TW_BOND_ETF_TAX_EXEMPT_UNTIL = "2036-12-31";

/**
 * 債券 ETF 在停徵期間賣出不課證交稅。只看 ETF 類型，因為其他證券的代號也會用 B、C 結尾，
 * 例如特別股 2881C 與牛熊證。
 */
export function isBondEtfTaxExempt(stockType: string, symbol: string, date: string): boolean {
  const kind = /^00\d{2,4}([BCD])$/.exec(String(symbol || ""))?.[1];
  if (stockType !== "etf" || !kind) return false;
  const from = kind === "D" ? TW_ACTIVE_BOND_ETF_TAX_EXEMPT_FROM : TW_BOND_ETF_TAX_EXEMPT_FROM;
  return isDateWithin(date, from, TW_BOND_ETF_TAX_EXEMPT_UNTIL);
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
