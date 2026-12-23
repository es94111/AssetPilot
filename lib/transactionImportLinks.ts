// 匯入交易時連結轉出與轉入。對應 Go 的 server/internal/imports/link.go，兩邊要一起改。

/** 還沒有連結的一筆交易，在檔案裡或已經在帳本裡。 */
export interface Half {
  id: string;
  kind: string;
  date: string;
  amount: number;
  /** 帳戶與轉入帳戶。看不懂的帳戶用名稱，空白代表不知道。 */
  from: string;
  to: string;
  note: string;
  linkedId: string;
}

export interface UnpairedTransfer {
  half: Half;
  reason: string;
}

function link(a: Half, b: Half): void {
  a.linkedId = b.id;
  b.linkedId = a.id;
}

const agree = (a: string, b: string) => !a || !b || a === b;
/** 兩邊都寫了帳戶就要相同，舊檔案沒有寫的不比對。 */
const matches = (out: Half, into: Half) => agree(out.from, into.to) && agree(out.to, into.from);
const routeOf = (...parts: string[]) => JSON.stringify(parts);

/** 同一天、同金額的轉帳。先連結帳戶與備註都對得上的，再來是帳戶完全對得上的，最後依先後連結沒有寫清楚帳戶的。 */
function pair(outs: Half[], ins: Half[]): void {
  if (outs.length === 0 || ins.length === 0) return;
  for (const noteOf of [(h: Half) => h.note, () => ""]) {
    const exact = new Map<string, Half[]>();
    for (const i of ins) {
      if (!i.from || !i.to || i.linkedId) continue;
      const route = routeOf(i.to, i.from, noteOf(i));
      const list = exact.get(route);
      if (list) list.push(i);
      else exact.set(route, [i]);
    }
    for (const list of exact.values()) list.reverse(); // 從後面取，才不必搬動整個陣列
    for (const o of outs) {
      const found = o.linkedId ? undefined : exact.get(routeOf(o.from, o.to, noteOf(o)))?.pop();
      if (found) link(o, found);
    }
  }
  let first = 0; // 這之前的轉入都已經連結
  for (const o of outs) {
    if (o.linkedId) continue;
    while (first < ins.length && ins[first].linkedId) first += 1;
    for (let n = first; n < ins.length; n += 1) {
      if (ins[n].linkedId || !matches(o, ins[n])) continue;
      link(o, ins[n]);
      break;
    }
  }
}

const isOut = (h: Half) => h.kind === "transfer_out";
const isFree = (h: Half) => !h.linkedId;

/**
 * 連結檔案裡的轉帳，回傳配不到的。另一半已經在帳本裡時接上那一筆。
 * load 讀取帳本裡這些日期還沒連結的轉帳，被連結到的放在 old，要另外更新。
 */
export function linkTransfers(halves: Half[], load: (dates: string[]) => Half[]): { unpaired: UnpairedTransfer[]; old: Half[] } {
  const groups = new Map<string, Half[]>();
  const keyOf = (h: Half) => h.date + "|" + h.amount;
  for (const h of halves) {
    if (h.kind !== "transfer_out" && h.kind !== "transfer_in") continue;
    const list = groups.get(keyOf(h));
    if (list) list.push(h);
    else groups.set(keyOf(h), [h]);
  }
  const dates = new Set<string>();
  for (const list of groups.values()) {
    pair(list.filter(isOut), list.filter((h) => !isOut(h)));
    if (list.some(isFree)) dates.add(list[0].date);
  }
  const known = dates.size > 0 ? load([...dates]) : [];
  const waiting = new Map<string, Half[]>();
  for (const h of known) {
    if (!groups.has(keyOf(h))) continue;
    const list = waiting.get(keyOf(h));
    if (list) list.push(h);
    else waiting.set(keyOf(h), [h]);
  }
  for (const [key, list] of waiting) {
    // 只連結檔案與帳本之間的，不動帳本裡原本就沒有連結的兩筆。
    const fresh = groups.get(key)!.filter(isFree);
    pair(fresh.filter(isOut), list.filter((h) => !isOut(h)));
    pair(list.filter(isOut), fresh.filter((h) => !isOut(h)));
  }
  const unpaired: UnpairedTransfer[] = [];
  for (const list of groups.values()) {
    const free = list.filter(isFree);
    for (const half of free.filter(isOut)) unpaired.push({ half, reason: "未找到對應轉入" });
    for (const half of free.filter((h) => !isOut(h))) unpaired.push({ half, reason: "未找到對應轉出" });
  }
  return { unpaired, old: known.filter((h) => h.linkedId) };
}
