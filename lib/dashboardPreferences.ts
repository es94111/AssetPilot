// 首頁要顯示哪些模組、怎麼排。設定跟著登入的人，存在 PUT /api/user/settings/home，網頁和 App 共用。
// 舊版 12 個模組的設定由伺服器轉換，這裡不必處理。

export const HOME_MODULES = ['recent', 'spending', 'netWorth', 'upcoming', 'heatmap', 'invest', 'goals'] as const;
export type HomeModule = (typeof HOME_MODULES)[number];

export interface HomeLayout {
  /** 全部模組的順序，包含關掉的。 */
  order: HomeModule[];
  hidden: HomeModule[];
}

/** 寬畫面分左右兩疊，模組固定在其中一邊，只能在那一邊裡排序。 */
const LEFT: readonly HomeModule[] = ['recent', 'spending', 'invest'];

const preset = (...shown: HomeModule[]): HomeLayout => {
  const rest = HOME_MODULES.filter((id) => !shown.includes(id));
  return { order: [...shown, ...rest], hidden: rest };
};

/** 三種現成的組合。daily 就是預設。 */
export const HOME_PRESETS = {
  daily: preset('recent', 'spending', 'netWorth', 'upcoming', 'heatmap'),
  assets: preset('netWorth', 'invest', 'upcoming', 'recent'),
  simple: preset('recent', 'upcoming'),
} as const satisfies Record<string, HomeLayout>;
export type HomePreset = keyof typeof HOME_PRESETS;
export const DEFAULT_HOME_LAYOUT = HOME_PRESETS.daily;

const known = (list: unknown): HomeModule[] =>
  Array.isArray(list) ? [...new Set(list)].filter((id): id is HomeModule => HOME_MODULES.includes(id as HomeModule)) : [];

/** 整理伺服器或記憶裡的設定：不認得的刪掉，缺少的補在最後面並先關著，新模組才不會突然出現。 */
export function normalizeHomeLayout(value: unknown): HomeLayout {
  const { order, hidden } = (value ?? {}) as { order?: unknown; hidden?: unknown };
  if (!Array.isArray(order)) return DEFAULT_HOME_LAYOUT;
  const listed = known(order);
  const missing = HOME_MODULES.filter((id) => !listed.includes(id));
  return { order: [...listed, ...missing], hidden: [...new Set([...known(hidden), ...missing])] };
}

export const visibleModules = ({ order, hidden }: HomeLayout) => order.filter((id) => !hidden.includes(id));

/** 分成左右兩疊。其中一疊是空的時候合成一疊，用整個寬度。 */
export function homeColumns(modules: readonly HomeModule[]): [HomeModule[], HomeModule[]] {
  const left = modules.filter((id) => LEFT.includes(id)), right = modules.filter((id) => !LEFT.includes(id));
  return left.length && right.length ? [left, right] : [[...modules], []];
}

export function toggleModule(layout: HomeLayout, id: HomeModule, on: boolean): HomeLayout {
  const hidden = layout.hidden.filter((other) => other !== id);
  return { order: layout.order, hidden: on ? hidden : [...hidden, id] };
}

/** 把 id 移到同一疊的第 to 個位置。stack 是畫面上那一疊目前的順序，另一疊不受影響。 */
export function moveModule(layout: HomeLayout, stack: readonly HomeModule[], id: HomeModule, to: number): HomeLayout {
  const from = stack.indexOf(id), target = Math.max(0, Math.min(stack.length - 1, to));
  if (from < 0 || from === target) return layout;
  const next = stack.filter((other) => other !== id);
  next.splice(target, 0, id);
  // 這一疊原本占的位置不變，只換裡面的內容。
  let at = 0;
  return { order: layout.order.map((other) => (stack.includes(other) ? next[at++] : other)), hidden: layout.hidden };
}

export const sameLayout = (a: HomeLayout, b: HomeLayout) =>
  a.order.join() === b.order.join() && [...a.hidden].sort().join() === [...b.hidden].sort().join();

/** 目前是哪一種組合。看得到的模組與順序相同就算，自己調過的是 null。 */
export function presetOf(layout: HomeLayout): HomePreset | null {
  const shown = visibleModules(layout).join();
  return (Object.keys(HOME_PRESETS) as HomePreset[]).find((name) => visibleModules(HOME_PRESETS[name]).join() === shown) ?? null;
}
