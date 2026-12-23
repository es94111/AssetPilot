// 匯入交易時把國外刷卡手續費接回原交易。對應 Go 的 server/internal/imports/fees.go，兩邊要一起改。
//
// 手續費是獨立的一筆支出，和原交易互相連結。匯出檔用「手續費原交易」欄位記下原交易的幣別與原幣金額，
// 例如「USD 100」，匯入時才接得回去。自己填「是」也可以，但同一天同帳戶有好幾筆國外消費時就分不出來。
import type { Half } from "./transactionImportLinks";

/** 整理「手續費原交易」。不是手續費時是空字串。 */
export function feeOf(value: unknown): string {
  const text = String(value || "").trim();
  if (["1", "true", "yes", "y", "是"].includes(text.toLowerCase())) return "是";
  const at = text.lastIndexOf(" ");
  if (at < 0) return "";
  const amount = Number(text.slice(at + 1));
  return Number.isFinite(amount) && amount > 0 ? purchaseKey(text.slice(0, at).trim(), amount) : "";
}

export const purchaseKey = (currency: string, original: number) => currency.toUpperCase() + " " + original;

export interface Purchase {
  half: Half;
  currency: string;
  original: number;
  /** 檔案裡的匯兌手續費，沒有寫是 0。 */
  fee: number;
}
export interface Fee {
  half: Half;
  feeOf: string;
}

/**
 * 把手續費接回同一天、同帳戶的原交易，回傳接上的手續費。接不上的當成一般支出。
 * load 讀取帳本裡這些日期還沒有手續費的支出，被連結到的放在 old，要另外更新。
 */
export function linkFees(fees: Fee[], purchases: Purchase[], load: (dates: string[]) => Purchase[]): { linked: Set<Half>; old: Half[] } {
  if (fees.length === 0) return { linked: new Set(), old: [] };
  let waiting = attach(fees, purchases);
  const known = waiting.length > 0 ? load(waiting.map(({ half }) => half.date)) : [];
  waiting = attach(waiting, known);
  const rest = new Set(waiting.map(({ half }) => half));
  return {
    linked: new Set(fees.map(({ half }) => half).filter((half) => !rest.has(half))),
    old: known.map(({ half }) => half).filter((half) => half.linkedId),
  };
}

const dayOf = (h: Half) => h.date + "\n" + h.from;

/** 回傳還接不上的手續費。 */
function attach(fees: Fee[], purchases: Purchase[]): Fee[] {
  const byDay = new Map<string, Purchase[]>();
  const byPurchase = new Map<string, Purchase[]>();
  const add = (map: Map<string, Purchase[]>, key: string, p: Purchase) => {
    const list = map.get(key);
    if (list) list.push(p);
    else map.set(key, [p]);
  };
  for (const p of purchases) {
    add(byPurchase, dayOf(p.half) + "\n" + purchaseKey(p.currency, p.original), p);
    if (p.currency.toUpperCase() !== "TWD") add(byDay, dayOf(p.half), p);
  }
  return fees.filter(({ half, feeOf: source }) => {
    if (half.kind !== "expense") return true;
    const day = dayOf(half);
    const list = (source === "是" ? byDay.get(day) : byPurchase.get(day + "\n" + source)) || [];
    // 匯兌手續費剛好相同的優先，再來是沒有寫的。
    const free = list.filter((p) => !p.half.linkedId);
    const unknown = free.filter((p) => p.fee === 0 && half.amount !== 0);
    let found = free.find((p) => p.fee === half.amount);
    if (!found && (source !== "是" || unknown.length === 1)) found = unknown[0]; // 只有一筆國外消費，不會弄錯
    if (!found) return true;
    half.linkedId = found.half.id;
    found.half.linkedId = half.id;
    return false;
  });
}
