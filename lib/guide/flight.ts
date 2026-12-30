/** 天空裡的航線：飛機停在現在這一步，走過的是實線，還沒到的是點線。 */
import { Cue } from './draft';
import type { Flight, Stop, Track } from './types';

type Point = { x: number; y: number };

/** 課程飛一站要多久 */
export const LEG = 640;

const round = (n: number, unit = 10) => Math.round(n * unit) / unit;
const bend = (a: number, b: number, t: number) => a + (b - a) * (3 * t * t - 2 * t * t * t);
/** 出發快、到站慢，和 tokens.json 的 ease 接近，但頭尾都平順，飛機才不會突然彈出去。 */
const glide = (t: number) => 1 - (1 - t) ** 3;
const lamp = (visible: number) => new Cue([visible]);
const track = (cue: Cue) => cue.track(-1)!;

/** 一條經過幾個點的路，用「第幾個點」取位置，可以有小數。 */
function road(knots: Point[]) {
  const along = (d: number): [number, number] => {
    const i = Math.min(knots.length - 2, Math.floor(d)), t = d - i, a = knots[i], b = knots[i + 1];
    return [a.x + (b.x - a.x) * t, bend(a.y, b.y, t)];
  };
  const cut = (from: number, to: number) => {
    const n = Math.max(2, Math.ceil((to - from) * 12));
    return Array.from({ length: n + 1 }, (_, i) => along(from + ((to - from) * i) / n)).flatMap(([x, y]) => [round(x), round(y)]);
  };
  const length = (pts: number[]) => {
    let sum = 0;
    for (let i = 2; i < pts.length; i += 2) sum += Math.hypot(pts[i] - pts[i - 2], pts[i + 1] - pts[i - 1]);
    return sum;
  };
  /** from 到 to 這一段，飛到 d 時走了幾成。 */
  const share = (from: number, to: number, d: number) => (d <= from ? 0 : Math.min(1, length(cut(from, d)) / length(cut(from, to))));
  return { along, cut, share };
}

interface Plan {
  knots: Point[];
  /** 什麼時候出發、從第幾個點到第幾個點 */
  legs: { start: number; from: number; to: number }[];
  /** 飛一段要多久 */
  ms: number;
  /** 哪幾段會畫成實線 */
  solid: [number, number][];
  stops: Stop[];
  mail?: Track;
}

function fly({ knots, legs, ms, solid, stops, mail }: Plan): Flight {
  const { along, cut, share } = road(knots), end = knots.length - 1, at: number[] = [], shares = solid.map((): number[] => []);
  const put = (t: number, d: number) => {
    const [x, y] = along(d), [x2, y2] = along(Math.min(end, d + 0.02));
    at.push(Math.round(t), round(x), round(y), round((Math.atan2(y2 - y, x2 - x || 1) * 180) / Math.PI));
    solid.forEach(([from, to], i) => shares[i].push(Math.round(t), round(share(from, to, d), 1000)));
  };
  put(0, legs[0].from);
  for (const { start, from, to } of legs) if (from !== to) for (let k = 0; k <= 12; k += 1) put(start + (ms * k) / 12, from + (to - from) * glide(k / 12));
  return { at, pts: cut(0, end), trails: solid.map(([from, to], i) => ({ pts: cut(from, to), p: shares[i] })), stops, ...(mail && { mail }) };
}

/** 課程：每一步一個有號碼的停靠點。飛機到站時圈讓位，離開後變成實心。 */
export function lessonFlight(starts: number[], mail: number | undefined): Flight {
  const n = starts.length, spots = starts.map((_, i) => ({ x: n === 1 ? 160 : 44 + (i * 232) / (n - 1), y: 38 - (i * 14) / Math.max(1, n - 1) }));
  const stops = spots.map((spot, i): Stop => ({
    ...spot,
    n: String(i + 1),
    ahead: track(lamp(i ? 1 : 0).to(starts[i] + LEG - 260, 160, 0)),
    past: track(i + 1 < n ? lamp(0).to(starts[i + 1] + 120, 160, 1) : lamp(0)),
  }));
  const letter = mail === undefined ? undefined
    : mail ? lamp(0).to(starts[mail] - 300, 220, 1).to(starts[mail] + LEG + 200, 260, 0) : lamp(1).to(1300, 260, 0);
  return fly({
    knots: [{ x: -16, y: 46 }, ...spots, { x: 336, y: 14 }],
    legs: starts.map((start, i) => ({ start, from: i || 1, to: i + 1 })),
    ms: LEG, solid: [[0, n + 1]], stops, mail: letter && track(letter),
  });
}
