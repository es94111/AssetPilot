/** 清單變動時誰要滑、滑多少、標哪幾列。只有計算，不碰瀏覽器，用 node 直接測。 */
export interface Place {
  top: number;
  height: number;
  /** 在哪一組裡，例如同一天的卡片。沒有就是空字串。 */
  group: string;
  /** 最後修改的時間（updatedAt）。日期標題這類不用標的是 NaN。 */
  version: number;
}
export type Places = ReadonlyMap<string, Place>;

/** 一次最多標幾列。匯入、批次修改時全部都是新的，標了等於沒標。 */
const MOST_FRESH = 3;
/** 位移超過這麼多種，是重新排序或整批更換，眼睛跟不上，直接換。 */
const MOST_STEPS = 4;

const sees = ({ top, height }: Place, view: number) => top < view && top + height > 0;

/** 剛記的、剛改的：修改時間比原本清單裡的每一列都新。刪除後從下一頁補上來的舊交易不算。 */
export function freshOf(before: Places, now: Places): string[] {
  const newest = Math.max(...[...before.values()].map(({ version }) => version || 0));
  const list = [...now].filter(([, { version }]) => version > newest).map(([id]) => id);
  return list.length > MOST_FRESH ? [] : list;
}

/** 每一列要從多遠的地方滑過來。看不到變動的地方時都不動，瀏覽器會自己維持捲動位置。 */
export function movesOf(before: Places, now: Places, view: number): Map<string, number> {
  const kept = (id: string) => { const old = before.get(id), place = now.get(id); return old && place && old.group === place.group ? { old, place } : null; };
  const changed = [...[...now].filter(([id]) => !kept(id)), ...[...before].filter(([id]) => !kept(id))];
  const moves = new Map<string, number>();
  if (changed.length && !changed.some(([, place]) => sees(place, view))) return moves;
  const shift = (id: string) => { const pair = kept(id); return pair ? pair.old.top - pair.place.top : 0; };
  for (const [id, place] of now) {
    const pair = kept(id);
    if (!pair || !(sees(pair.old, view) || sees(place, view))) continue;
    // 整組一起動時，裡面的列不用再動一次。
    const by = shift(id) - (place.group ? shift(place.group) : 0);
    if (Math.abs(by) >= 1) moves.set(id, by);
  }
  return new Set([...moves.values()].map(Math.round)).size > MOST_STEPS ? new Map() : moves;
}
