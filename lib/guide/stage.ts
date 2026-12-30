/**
 * 把教學的劇本排成畫面與時間。
 *
 * 劇本在 shared/guide/scenes.json，只寫「有哪些東西」和「每一步做什麼」。位置、時間、換場都在這裡決定，
 * 而且只算一次：網頁直接用，App 用 tools/generate-app-content.mjs 產生好的結果，兩邊只負責畫。
 * 放不下、指到不存在的東西會直接丟出錯誤，測試就會擋下來，不會等到畫面上才發現。
 */
import { blockOf, type Block, type Spot } from './blocks';
import { box, Cue, group, icon, measure, seen, text, W, X, type Draft } from './draft';
import { cardFlight, LEG, lessonFlight, TAKEOFF } from './flight';
import type { Part, Scene, Timeline } from './types';

export type { Flight, Item, Part, Scene, Stop, Timeline, Track } from './types';

/** 舞台的格子。兩個平台都畫在 320 寬的格子裡，再整張等比例放大，所以不必各自處理窄螢幕。 */
export const STAGE = { width: 320, /** 課程 */ lesson: 240, /** 首頁的引導卡，只放得下一個積木 */ card: 124 } as const;
/** 白紙的位置，以及裡面放積木的上下界 */
const PAPER = { lesson: { y: 56, h: 172, top: 86, bottom: 222 }, card: { y: 54, h: 60, top: 62, bottom: 106 } } as const;

/** 換畫面、手指移動、按下、按完停一下、每一步最後停多久（毫秒） */
const ENTER = 260, TRAVEL = 340, PRESS = 100, SETTLE = 260, HOLD = 700;
/**
 * 讀完一步要多久：起步 0.9 秒，之後每秒 6 個字。
 * Netflix 繁中字幕的上限是成人每秒 9 字、兒童 7 字，這裡還要同時看圖，所以再慢一點。
 */
export const readingTime = (step: string) => 900 + Math.round((measure(step, 1) * 1000) / 6);

/** 課程。stepTexts 是 lessons.json 的步驟，用來決定每一步要停多久。 */
export const compile = (scene: Scene, stepTexts: readonly string[]) => arrange(scene, stepTexts, 'lesson', 0);
/** 首頁的引導卡：只有一步，五秒內播完就停。done 是起步清單已經完成幾件。 */
export const compileCard = (scene: Scene, done = 0) => arrange(scene, [''], 'card', done);

/** 一個畫面：積木由上往下排，間隔平均分開，內容少時放在正中間。 */
function layOut({ title, items }: Scene['views'][number], size: 'lesson' | 'card') {
  if ((size === 'lesson') !== Boolean(title)) throw new Error(size === 'lesson' ? '課程的每個畫面都要有標題' : '引導卡放不下標題');
  const { y: paperY, h: paperH, top, bottom } = PAPER[size], room = bottom - top;
  const heights = items.map((item) => (item.over ? 0 : blockOf(item)(item, 0).h)), slots = items.filter((item) => !item.over).length;
  const sum = heights.reduce((a, b) => a + b, 0), gap = Math.min(9, (room - sum) / Math.max(1, slots - 1));
  if (gap < 4 || sum > room) throw new Error(`「${title}」太高：${sum} ＋ 間隔，只有 ${room}`);
  let y = top + (room - sum - gap * (slots - 1)) / 2, last = y;
  const named: Record<string, Block> = {};
  const parts: Draft[] = title ? [text(X, 73, title, 12, 700, 'text2'), text(X + W, 73, '示範', 12, 400, 'text3', 'end')] : [];
  items.forEach((item, i) => {
    if (!item.over) { last = y; y += heights[i] + gap; }
    const block = blockOf(item)(item, Math.round(last * 10) / 10);
    seen(block.group);
    block.group.m = new Cue([0, 0]);
    parts.push(block.group);
    if (item.id) named[item.id] = block;
  });
  const all: Draft = { k: 'g', parts, at: [160, paperY + paperH / 2], o: new Cue([0]), m: new Cue([0, 8]) };
  return { named, group: all };
}

function arrange(scene: Scene, stepTexts: readonly string[], size: 'lesson' | 'card', done: number): Timeline {
  if (scene.steps.length !== stepTexts.length) throw new Error(`劇本有 ${scene.steps.length} 步，文字有 ${stepTexts.length} 步`);
  const views = scene.views.map((view) => layOut(view, size)), rings: Draft[] = [];
  views[0].group.o!.start(1);
  views[0].group.m!.start(0, 0);
  // 手指：外面加一圈卡片色，按在紫色按鈕上也看得見。
  const finger = group([box(-13, -13, 26, 26, 13, { line: 'surface' }), box(-12, -12, 24, 24, 12, { fill: 'accent/22', line: 'accent' })], [0, 0]);
  finger.o = new Cue([0]);
  finger.m = new Cue([262, PAPER[size].bottom - 8]);
  finger.s = new Cue([1, 1]);

  let current = 0, t = 0, ring: Draft | undefined, undo: ((t: number) => void)[] = [];

  const find = (name: string): [Spot, Block] => {
    const [id, sub = ''] = name.split('.'), block = views[current].named[id];
    const spot = block && (block.spots[sub] ?? (sub === '' ? Object.values(block.spots)[0] : undefined));
    if (!spot) throw new Error(`第 ${current + 1} 個畫面沒有「${name}」`);
    return [spot, block];
  };
  const quiet = (at: number) => { ring?.o!.to(at, 140, 0); ring = undefined; };
  /** 框住一個東西。按下時也會框，靜態畫面才看得出按了哪裡。 */
  const frame = (spot: Spot, at: number) => {
    quiet(at);
    ring = box(spot.x - 2, spot.y - 2, spot.w + 4, spot.h + 4, spot.r + 2, { line: 'accent' });
    ring.o = new Cue([0]).to(at, 160, 1);
    ring.at = [spot.x + spot.w / 2, spot.y + spot.h / 2];
    ring.s = new Cue([1.05, 1.12]).to(at, 220, 1, 1);
    rings.push(ring);
  };
  const go = (index: number, at: number) => {
    if (!views[index]) throw new Error(`沒有第 ${index + 1} 個畫面`);
    quiet(at);
    finger.o!.to(at, 120, 0);
    // 前後疊一點，中間才不會閃過一張白紙。
    views[current].group.o!.to(at, 160, 0);
    views[index].group.o!.to(at + 30, 200, 1);
    views[index].group.m!.to(at + 30, ENTER, 0, 0);
    current = index;
  };

  /** 每個動作從 t 開始，做完把 t 往後推。 */
  const verbs: Record<string, (name: string, value: string) => void> = {
    /** 換到第幾個畫面，從 0 算 */
    go(index) { go(Number(index), t); t += ENTER + 220; },
    wait(ms) { t += Number(ms); },
    tap(name) {
      const [spot] = find(name), arrive = t + TRAVEL;
      if (!spot.tap) throw new Error(`「${name}」不能按`);
      finger.o!.to(t, 140, 1);
      // 寬的東西按在右邊一點，才不會蓋住文字。
      finger.m!.to(t, TRAVEL, spot.x + spot.w * (spot.w > 90 ? 0.62 : 0.5), spot.y + spot.h * 0.58);
      finger.s!.to(arrive, PRESS, 0.74, 0.74).to(arrive + PRESS, 200, 1, 1);
      frame(spot, arrive + 40);
      const back = spot.tap(arrive + PRESS);
      if (back) undo.push(back);
      t = arrive + PRESS + SETTLE;
    },
    type(name, value) {
      const [spot] = find(name);
      if (!spot.type) throw new Error(`「${name}」不能打字`);
      quiet(t);
      finger.o!.to(t, 140, 0);
      t += spot.type(t, value) + 160;
    },
    set(name, value) {
      const [spot] = find(name);
      if (!spot.set) throw new Error(`「${name}」不能換內容`);
      spot.set(t, value);
      t += 340;
    },
    /** 長條或走勢線畫到幾成，0～100 */
    fill(name, value) {
      const [spot] = find(name);
      if (!spot.fill) throw new Error(`「${name}」沒有長度`);
      spot.fill(t, Number(value));
      t += 460;
    },
    show(name) {
      const [spot, block] = find(name), one = name.includes('.') ? spot.group : block.group, first = seen(one).o!.fresh; // 第一次出現的東西，開場時看不見
      if (first) one.o!.start(0);
      one.o!.to(t, 200, 1);
      if (first && one === block.group) one.m!.start(0, 10).to(t, 280, 0, 0);
      if (first && one !== block.group) (one.s ??= new Cue([1, 1])).start(0.6, 0.6).to(t, 300, 1, 1);
      t += 320;
    },
    hide(name) {
      const [spot, block] = find(name);
      seen(name.includes('.') ? spot.group : block.group).o!.to(t, 180, 0);
      t += 220;
    },
    look(name) { const [spot] = find(name); finger.o!.to(t, 140, 0); frame(spot, t); t += 420; },
    check(name) {
      const [spot] = find(name), [x, y] = spot.badge ?? [Math.min(291, spot.x + spot.w - 4), spot.y + 3];
      const badge = group([box(x - 7.5, y - 7.5, 15, 15, 7.5, { fill: 'accent', line: 'surface' }), icon(x - 5, y - 5, 10, 'check', 'onAccent')], [x, y]);
      quiet(t);
      badge.o = new Cue([0]).to(t, 120, 1);
      badge.s = new Cue([0.4, 0.4]).to(t, 260, 1, 1);
      views[current].group.parts!.push(badge);
      t += 320;
    },
    /** 兩個一樣高的積木對調位置 */
    swap(name, other) {
      const [spot, block] = find(name), [otherSpot, otherBlock] = find(other), d = otherSpot.y - spot.y;
      block.group.m!.to(t, 320, 0, d);
      otherBlock.group.m!.to(t, 320, 0, -d);
      t += 380;
    },
  };
  const play = (beat: string) => {
    const [verb, name = '', ...rest] = beat.split(' ');
    if (!verbs[verb]) throw new Error(`看不懂的動作「${beat}」`);
    verbs[verb](name, rest.join(' '));
  };

  const steps = scene.steps.map((beats, i) => {
    const start = t;
    if (i) { quiet(t); for (const back of undo) back(t); undo = []; }
    t += i ? LEG - 120 : 420; // 飛機快到站時，畫面才開始動
    let queue = beats;
    // 換畫面和飛行同時開始，不必等飛機。
    if (i && beats[0]?.startsWith('go ')) { go(Number(beats[0].slice(3)), start); queue = beats.slice(1); }
    try { queue.forEach(play); } catch (error) { throw new Error(`第 ${i + 1} 步：${(error as Error).message}`); }
    finger.o!.to(t + 120, 160, 0); // 框留著，手指先收起來，靜態畫面才不會蓋住字
    t = size === 'card' ? Math.max(t + 400, TAKEOFF + LEG + 500) : Math.max(t + HOLD, start + readingTime(stepTexts[i]));
    return { start, still: t };
  });

  const { y, h } = PAPER[size];
  return {
    height: STAGE[size], paper: { y, h }, total: Math.ceil(t), steps,
    parts: [...views.map((view) => finish(view.group)), ...rings.map(finish), finish(finger)],
    flight: size === 'card' ? cardFlight(scene, done) : lessonFlight(steps.map((step) => step.start), scene.mail),
  };
}

/** 動作都排好了，把累積的時間換成軌道。不會動的就不寫。 */
function finish({ o, m, s, p, parts, at, ...rest }: Draft): Part {
  const out: Record<string, unknown> = { ...rest };
  if (parts) out.parts = parts.map(finish);
  const tracks = { o: o?.track(1), m: m?.track(0, 0), s: s?.track(1, 1), p: p?.track(1) };
  for (const [key, track] of Object.entries(tracks)) if (track) out[key] = track;
  if (tracks.s) out.at = at;
  return out as unknown as Part;
}
