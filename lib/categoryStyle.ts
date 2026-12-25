import rules from '@/shared/design/categories.json';
import tokens from '@/shared/design/tokens.json';

/**
 * 由分類名稱決定圖示與顏色，和手機 App 用同一份 shared/design/categories.json。
 * 畫面上請用 <CategoryIcon>；圖表要顏色時用 categoryColor(tone)。
 */

export type CategoryTone = 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10;

export interface CategoryStyleInput {
  name: string;
  /** 父分類的名稱。 */
  parent?: string | null;
  /** 帳本裡存的顏色。 */
  color?: string | null;
  kind?: 'income' | 'expense';
}

export interface CategoryStyle {
  /** lucide 圖示名稱。 */
  icon: string;
  /** 1～10 是分類色，0 是「其他」。 */
  tone: CategoryTone;
}

const { color } = tokens;
const TONE_COLORS = [
  color.cat1.light, color.cat2.light, color.cat3.light, color.cat4.light, color.cat5.light,
  color.cat6.light, color.cat7.light, color.cat8.light, color.cat9.light, color.cat10.light,
].map((hex) => hex.toLowerCase());
const OLD_DEFAULTS = new Set(rules.oldDefaults);

/** 色碼轉成 OKLCH：亮度、彩度、色相（度）。 */
function oklch(hex: string) {
  const [r, g, b] = [1, 3, 5].map((start) => {
    const channel = parseInt(hex.slice(start, start + 2), 16) / 255;
    return channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
  }) as [number, number, number];
  const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  const a = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s;
  const bb = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s;
  return {
    lightness: 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
    chroma: Math.hypot(a, bb),
    hue: (Math.atan2(bb, a) * 180) / Math.PI,
  };
}

const TONES = TONE_COLORS.map(oklch);

/** 自訂顏色找最接近的一格；接近灰色的歸「其他」。 */
function nearestTone(hex: string): CategoryTone {
  const target = oklch(hex);
  if (target.chroma < 0.03) return 0;
  let best = 0;
  let smallest = Infinity;
  TONES.forEach((tone, index) => {
    const turn = Math.abs(target.hue - tone.hue) % 360;
    const distance = Math.min(turn, 360 - turn) + 40 * Math.abs(target.lightness - tone.lightness);
    if (distance < smallest) {
      smallest = distance;
      best = index + 1;
    }
  });
  return best as CategoryTone;
}

const clean = (text?: string | null) => (text ?? '').trim().toLowerCase();

function firstMatch<T extends { words: string[] }>(list: T[], name: string) {
  return name ? list.find(({ words }) => words.some((word) => name.includes(word))) : undefined;
}

export function categoryStyle({ name, parent, color: stored, kind = 'expense' }: CategoryStyleInput): CategoryStyle {
  const own = clean(name);
  const top = clean(parent);
  const icon = (firstMatch(rules.icons, own) ?? firstMatch(rules.icons, top))?.icon
    ?? (kind === 'income' ? 'banknote' : 'tag');

  const saved = clean(stored);
  const hex = /^#[0-9a-f]{6}$/.test(saved) ? saved : '';
  const exact = TONE_COLORS.indexOf(hex);
  if (exact >= 0) return { icon, tone: (exact + 1) as CategoryTone };
  if (!hex || OLD_DEFAULTS.has(hex)) {
    const byName = firstMatch(rules.tones, top || own);
    if (byName) return { icon, tone: byName.tone as CategoryTone };
  }
  return { icon, tone: hex ? nearestTone(hex) : 0 };
}

/** 分類色的樣式值，淺色與深色會自己換。 */
export function categoryColor(tone: CategoryTone) {
  return tone === 0 ? 'var(--cat-other)' : `var(--cat${tone})`;
}
