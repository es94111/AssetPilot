// 證交所與櫃買「個股日成交資訊」每一欄的位置。欄位順序改變時不能把最低價當成收盤價。

export interface DayColumns {
  date: number;
  volume: number;
  open: number;
  high: number;
  low: number;
  close: number;
}

const DEFAULT_COLUMNS: DayColumns = { date: 0, volume: 1, open: 3, high: 4, low: 5, close: 6 };

/**
 * 依回應的 fields 找出欄位。沒有 fields 時用固定的位置，有 fields 卻對不上時回傳 null，要當成查不到。
 * 證交所寫「收盤價」，櫃買寫「收盤」與「日 期」。
 */
export function dayColumns(fields: unknown): DayColumns | null {
  if (fields === undefined || fields === null) return DEFAULT_COLUMNS;
  if (!Array.isArray(fields)) return null;
  const names = fields.map((name) => String(name).replace(/\s/g, ""));
  const find = (...wanted: string[]) => names.findIndex((name) => wanted.includes(name));
  const columns = {
    date: find("日期"),
    volume: find("成交股數", "成交張數"),
    open: find("開盤價", "開盤"),
    high: find("最高價", "最高"),
    low: find("最低價", "最低"),
    close: find("收盤價", "收盤"),
  };
  return Object.values(columns).includes(-1) ? null : columns;
}
