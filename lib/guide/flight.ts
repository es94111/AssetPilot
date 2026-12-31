/** 天空裡的航線：飛機停在現在這一步，走過的是實線，還沒到的是點線。 */
import { Cue } from './draft';
import type { Flight, Scene, Stop, Track } from './types';

type Point = { x: number; y: number };

/** 課程飛一站要多久 */
export const LEG = 640;
/** 引導卡先讓人看清楚原本的樣子，飛機才起飛 */
export const TAKEOFF = 900;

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

/** 起步清單：四件事是四個停靠點，做完一件往前飛一站。停在兩站中間，才不會蓋住站。 */
function listFlight(done: number, stay: boolean): Flight {
  const arrive = TAKEOFF + LEG - 300, runway = { x: 30, y: 39 };
  const spots = [{ x: 88, y: 32.5 }, { x: 148, y: 27 }, { x: 208, y: 21.5 }, { x: 268, y: 17.5 }];
  const stops = spots.map((spot, i): Stop => {
    const now = i === done && !stay;
    return {
      ...spot,
      ahead: track(i < done ? lamp(0) : now ? lamp(1).to(arrive, 160, 0) : lamp(1)),
      past: track(i < done ? lamp(1) : now ? lamp(0).to(arrive, 160, 1) : lamp(0)),
    };
  });
  return fly({
    knots: [runway, { x: 118, y: 30 }, { x: 178, y: 24 }, { x: 238, y: 19 }, { x: 300, y: 16 }, { x: 340, y: 13 }],
    legs: [{ start: TAKEOFF, from: done, to: stay ? done : done + 1 }],
    ms: LEG + 160, solid: [[0, 5]], stops,
  });
}

/** 好久不見：上次記到的地方和今天之間沒有紀錄，留著點線；今天以後再接上實線。 */
function gapFlight([then, today]: [string, string]): Flight {
  const knots = [{ x: -16, y: 34 }, { x: 78, y: 30 }, { x: 210, y: 24 }, { x: 268, y: 20 }, { x: 336, y: 14 }], arrive = TAKEOFF + 700;
  return fly({
    knots,
    legs: [{ start: TAKEOFF, from: 1.16, to: 3 }],
    ms: 1300, solid: [[0, 1], [2, 4]],
    stops: [
      { ...knots[1], label: then, ahead: track(lamp(0)), past: track(lamp(1)) },
      { ...knots[2], label: today, ahead: track(lamp(1).to(arrive, 160, 0)), past: track(lamp(0).to(arrive, 160, 1)) },
    ],
  });
}

/** 從左邊飛進來停在中間，可以帶著信。 */
const cruiseFlight = (mail: boolean): Flight => fly({
  knots: [{ x: -24, y: 40 }, { x: 160, y: 27 }, { x: 344, y: 16 }],
  legs: [{ start: 0, from: 0, to: 1.1 }],
  ms: 1100, solid: [[0, 2]], stops: [], mail: mail ? track(lamp(1).to(1400, 260, 0)) : undefined,
});

/** done 是起步清單已經完成幾件。 */
export function cardFlight(scene: Scene, done: number): Flight {
  if (scene.flight === 'list') return listFlight(done, scene.stay === true);
  if (scene.flight === 'cruise') return cruiseFlight(scene.mail !== undefined);
  if (scene.flight) return gapFlight(scene.flight.gap);
  throw new Error('引導卡要寫 flight');
}
