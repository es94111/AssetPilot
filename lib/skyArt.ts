// 天空上的遠山、星星、雲。亂數種子固定，每次、每台裝置都長得一樣，不會跳動。
import { overlaps, type Box, type Point } from './chartScale';

const random = (seed: number) => () => ((seed = (seed * 16807) % 2147483647) / 2147483647);

/** 山稜線：先給幾個山頭，再用中點位移補細節。回傳可以直接填色的封閉路徑。 */
function ridge(peaks: readonly Point[], width: number, floor: number, rough: number, seed: number): string {
  const next = random(seed);
  let points = peaks.map(([x, y]): Point => [x * width, y]);
  for (let depth = 0, shift = rough; depth < 5; depth += 1, shift *= 0.5) {
    points = points.flatMap((p, i): Point[] => {
      const to = points[i + 1];
      return to ? [p, [(p[0] + to[0]) / 2, (p[1] + to[1]) / 2 + (next() - 0.5) * shift]] : [p];
    });
  }
  return `M0 ${floor}L${points.map(([x, y]) => `${x.toFixed(1)} ${y.toFixed(1)}`).join('L')}L${width} ${floor}Z`;
}

export const RIDGE_HEIGHT = 120;

export interface SkyArt { width: number; far: string; middle: string; near: string; front: string }

/** 寬畫面：遠處是一整排山脈，中央有主峰。 */
export const WIDE_ART: SkyArt = {
  width: 1600,
  far: ridge([[0, 58], [0.06, 40], [0.13, 57], [0.21, 33], [0.27, 44], [0.33, 27], [0.39, 48], [0.5, 60], [0.58, 41], [0.64, 47], [0.71, 25], [0.77, 45], [0.86, 38], [0.93, 54], [1, 42]], 1600, RIDGE_HEIGHT, 13, 7),
  middle: ridge([[0, 64], [0.1, 72], [0.18, 58], [0.3, 70], [0.42, 60], [0.55, 74], [0.66, 60], [0.8, 71], [0.9, 61], [1, 70]], 1600, RIDGE_HEIGHT, 10, 23),
  near: ridge([[0, 86], [0.12, 76], [0.25, 90], [0.45, 80], [0.6, 91], [0.78, 79], [1, 87]], 1600, RIDGE_HEIGHT, 7, 41),
  front: ridge([[0, 95], [0.1, 86], [0.24, 97], [0.4, 88], [0.56, 98], [0.7, 87], [0.86, 96], [1, 89]], 1600, RIDGE_HEIGHT, 6, 67),
};

/** 手機：山頭比較少，線條才不會太碎。 */
export const NARROW_ART: SkyArt = {
  width: 480,
  far: ridge([[0, 60], [0.14, 46], [0.27, 62], [0.45, 56], [0.62, 66], [0.8, 40], [0.9, 50], [1, 44]], 480, RIDGE_HEIGHT, 11, 11),
  middle: ridge([[0, 66], [0.2, 74], [0.42, 65], [0.66, 76], [0.86, 63], [1, 70]], 480, RIDGE_HEIGHT, 8, 29),
  near: ridge([[0, 80], [0.25, 88], [0.52, 80], [0.76, 90], [1, 82]], 480, RIDGE_HEIGHT, 6, 53),
  front: ridge([[0, 92], [0.2, 86], [0.46, 95], [0.74, 87], [1, 93]], 480, RIDGE_HEIGHT, 4, 67),
};

export interface Star { x: number; y: number; r: number; o: number; bright: boolean }

/** 星星，x 與 y 是 0～1。越靠近地平線越少，只有幾顆特別亮。 */
export const STARS: readonly Star[] = (() => {
  const next = random(11);
  return Array.from({ length: 150 }, () => {
    const x = next(), y = next() ** 1.35 * 0.8, size = next() ** 4;
    return { x, y, r: 0.5 + size * 1.15, o: (0.28 + next() * 0.55) * (1 - y * 0.55), bright: size > 0.7 };
  });
})();

/** 雲可以放的位置：[x 佔寬度的比例, y 的 px]，由最好看的排起。實際只用沒有文字的位置。 */
const WIDE_SPOTS = [[0.38, 92], [0.415, 178], [0.83, 44], [0.47, 60], [0.55, 130], [0.62, 200], [0.4, 240], [0.7, 150], [0.9, 120]];
const NARROW_SPOTS = [[0.77, 146], [0.77, 86], [0.77, 112], [0.8, 60], [0.77, 172], [0.8, 200], [0.7, 30], [0.62, 230]];

export interface Cloud { x: number; y: number; half: number }

/** 放雲：寬畫面最多三朵、手機最多兩朵，不壓到任何文字。放不下就不放。 */
export function placeClouds(width: number, quiet: readonly Box[], bottom: number): Cloud[] {
  const wide = width >= 600, out: Cloud[] = [];
  const area = (c: Cloud): Box => ({ x: c.x - c.half * 0.92, y: c.y - 20, w: c.half * 1.84, h: 40 });
  for (const half of wide ? [118, 70, 150] : [80, 52]) {
    const spot = (wide ? WIDE_SPOTS : NARROW_SPOTS).map(([x, y]) => ({ x: x * width, y, half }))
      .find((c) => c.y < bottom && !quiet.some((box) => overlaps(box, area(c))) && !out.some((other) => overlaps(area(other), area(c), 24)));
    if (spot) out.push(spot);
  }
  return out;
}

/** 一朵捲雲：很扁的橢圓疊在一起，中間厚、兩端淡。單位是雲寬的一半。 */
export const CIRRUS: readonly { dx: number; dy: number; rx: number; ry: number; o: number }[] = [
  { dx: 0, dy: 0, rx: 1, ry: 5, o: 0.42 },
  { dx: 0.3, dy: -8, rx: 0.66, ry: 3.2, o: 0.4 },
  { dx: -0.34, dy: 7, rx: 0.52, ry: 2.4, o: 0.34 },
  { dx: 0.56, dy: -14, rx: 0.38, ry: 1.7, o: 0.32 },
  { dx: 0.1, dy: 3, rx: 0.42, ry: 4, o: 0.3 },
  { dx: -0.62, dy: 12, rx: 0.3, ry: 1.5, o: 0.24 },
];
