import tokens from '@/shared/design/tokens.json';

export type Kind = 'expense' | 'income';
export interface Category { id: string; name: string; type: Kind; color: string | null; isDefault?: boolean; sortOrder?: number | null; parentId: string }
/** 加上 usage=1 讀到的。筆數只算直接記在這個分類的，不含子分類。 */
export interface UsedCategory extends Category { usedCount: number; usedThisYear: number }
export const CATEGORIES_URL = '/api/categories?usage=1';
export interface Group { parent: Category; children: Category[] }

const { color } = tokens;
/** 可以選的分類色，第 n 個就是畫面上的 --cat{n+1}。存淺色的色碼，深色主題會自己換。 */
export const SWATCHES = [color.cat1, color.cat2, color.cat3, color.cat4, color.cat5, color.cat6, color.cat7, color.cat8, color.cat9, color.cat10].map((tone) => tone.light.toLowerCase());
/** 完全沒有色相，categoryStyle 才會歸到「其他」。catOther 自己帶一點藍，存它會變成深藍色。 */
export const GREY = '#808080';
/** 舊的預設色。categoryStyle 看到它時依名稱決定顏色，所以拿來當「自動」。 */
export const AUTO = '#94a3b8';

/** 存著的顏色在選色盤裡是哪一格。自己調過的舊顏色回傳 custom，不會被改掉。 */
export function swatchOf(stored: string | null | undefined, isOldDefault: (hex: string) => boolean): number | 'auto' | 'grey' | 'custom' {
  const hex = (stored ?? '').toLowerCase();
  if (!/^#[0-9a-f]{6}$/.test(hex) || isOldDefault(hex)) return 'auto';
  if (hex === GREY) return 'grey';
  const at = SWATCHES.indexOf(hex);
  return at >= 0 ? at : 'custom';
}

/** 依伺服器的順序分組。父分類不見的子分類自己放在最上層，不能因此消失。 */
export function groupCategories(categories: readonly Category[], kind: Kind): Group[] {
  const mine = categories.filter((category) => category.type === kind), ids = new Set(mine.map(({ id }) => id));
  return mine.filter(({ parentId }) => !parentId || !ids.has(parentId))
    .map((parent) => ({ parent, children: mine.filter(({ parentId }) => parentId === parent.id) }));
}

const clean = (text: string) => text.trim().toLowerCase();

/** 父分類符合就整組留著，子分類符合時只留那幾個。 */
export function searchGroups(groups: readonly Group[], keyword: string): Group[] {
  const word = clean(keyword);
  if (!word) return [...groups];
  return groups.flatMap((group) => {
    if (clean(group.parent.name).includes(word)) return [group];
    const children = group.children.filter(({ name }) => clean(name).includes(word));
    return children.length ? [{ ...group, children }] : [];
  });
}

/**
 * 卡片排成多欄時，真正用得到幾欄。瀏覽器會讓每欄差不多高，8 張差不多的卡給 5 欄只會用到 4 欄，
 * 右邊整欄空著，所以先算好再指定。高度用列數估：父分類那一列加上間距，大約是子分類的 1.5 倍。
 */
export function columnsFor(groups: readonly Group[], most: number): number {
  const heights = groups.map(({ children }) => 3 + 2 * children.length), wanted = Math.max(1, Math.min(most, heights.length));
  const needed = (tallest: number) => {
    let columns = 1, filled = 0;
    for (const height of heights) {
      if (filled && filled + height > tallest) { columns += 1; filled = 0; }
      filled += height;
    }
    return columns;
  };
  let tallest = Math.max(0, ...heights);
  while (needed(tallest) > wanted) tallest += 1;
  return needed(tallest);
}

/** 同一層、同一種收支不能同名，和伺服器的規則相同。 */
export const nameTaken = (categories: readonly Category[], { id, name, type, parentId }: { id: string; name: string; type: Kind; parentId: string }) =>
  categories.some((other) => other.id !== id && other.type === type && (other.parentId || '') === parentId && other.name === name.trim());

/** 自己加上底下的子分類。 */
export const withChildren = (categories: readonly Category[], id: string) => [id, ...categories.filter(({ parentId }) => parentId === id).map((child) => child.id)];

/** 這一組用了幾筆，包含子分類，和點進交易頁看到的相同。 */
export function usedBy(categories: readonly UsedCategory[], id: string) {
  const own = new Set(withChildren(categories, id));
  return categories.reduce((sum, row) => (own.has(row.id) ? { total: sum.total + row.usedCount, year: sum.year + row.usedThisYear } : sum), { total: 0, year: 0 });
}

/** 刪除時可以改到哪些分類：同一種收支，不能是正要刪的。 */
export const moveTargets = (categories: readonly Category[], category: Category) => {
  const going = new Set(withChildren(categories, category.id));
  return groupCategories(categories, category.type).flatMap(({ parent, children }) => [parent, ...children]).filter(({ id }) => !going.has(id));
};

export const yearRange = (today: string) => ({ from: `${today.slice(0, 4)}-01-01`, to: `${today.slice(0, 4)}-12-31` });
/** 交易頁，包含子分類。沒有日期就是全部。 */
export const categoryHref = (id: string, today?: string) => {
  const year = today ? yearRange(today) : null;
  return `/finance/transactions?${new URLSearchParams({ categoryId: id, ...(year && { dateFrom: year.from, dateTo: year.to }) })}`;
};

export const moved = <T,>(list: readonly T[], from: number, to: number) => {
  const next = [...list];
  next.splice(to, 0, ...next.splice(from, 1));
  return next;
};
