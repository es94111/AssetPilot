// 首頁航線的計算。x 軸是這個月的日期，y 軸是累計花費；下面的長條和航線同寬，飛機正下方就是「今天」。
import { crosses, placeLabels, textWidth, type Box, type Label, type Point } from './chartScale';

export interface RouteInput {
  /** 這個月有幾天。 */
  days: number;
  /** 每天花多少。本月到今天為止，過去的月份到月底。 */
  daily: readonly number[];
  /** 上個月每天花多少，整個月。沒有資料就給空陣列。 */
  previousDaily: readonly number[];
  /** 沒有設總預算就是 null。fixedLeft 是到月底以前還沒扣的固定支出。 */
  budget: { total: number; fixedLeft: number } | null;
  /** 日期在今天以後、已經先記好的支出，不在 daily 裡。錢不能再花，所以和固定支出一起留著。 */
  later?: number;
  /** 是不是這個月。過去的月份沒有飛機。 */
  current: boolean;
  /** 還沒扣的固定支出在哪一天扣。沒給就平均放進剩下的日子。 */
  planned?: readonly { day: number; amount: number }[];
}

/** 虛線（前一個月）怎麼稱呼。看過去的月份時，「上月」會讓人以為是現在的上個月，直接寫月份。 */
export const previousName = (t: (key: string, values?: Record<string, number>) => string, month: number, current: boolean): string =>
  current ? t('ui.route.previous') : t('ui.chart.month', { month: month === 1 ? 12 : month - 1 });

/** 第幾天結束時，累計多少。第 0 天是 0。 */
export interface RouteDay { day: number; value: number }

export interface RouteModel {
  days: number;
  today: number;
  current: boolean;
  spent: number;
  flown: RouteDay[];
  previous: RouteDay[];
  /** 今天到月底。沒有預算、過去的月份、或今天就是最後一天時是空的。 */
  plan: RouteDay[];
  budget: { total: number; fixedLeft: number; left: number } | null;
  /** ok：預算內。tight：還沒超出，但扣掉固定支出就會超出。over：已經超出。none：沒有預算。 */
  status: 'ok' | 'tight' | 'over' | 'none';
  /** 超出多少。over 是已花（包含先記好的）減預算；tight 是扣掉固定支出後會超出多少；其他是 0。 */
  excess: number;
  /** y 軸最高的數字。 */
  top: number;
}

export interface MonthBudget {
  /** 這個月全部的支出，包含日期在今天之後、已經先記好的。 */
  expense: number;
  /** left 是伺服器算好的：預算減全部支出，再減還沒扣的固定支出。 */
  budget: { total: number; left: number } | null;
  current: boolean;
}

/**
 * 主數字用的判斷，和 App 的 `home/headline.dart` 相同。航線只畫到今天，不能拿來判斷：
 * 先記了下週的支出而超過預算時，會寫出「還能花」負數。
 */
export function budgetStatus({ expense, budget, current }: MonthBudget): Pick<RouteModel, 'status' | 'excess'> {
  if (!budget) return { status: 'none', excess: 0 };
  if (expense > budget.total) return { status: 'over', excess: expense - budget.total };
  return current && budget.left < 0 ? { status: 'tight', excess: -budget.left } : { status: 'ok', excess: 0 };
}

const running = (daily: readonly number[]): RouteDay[] => {
  let value = 0;
  return [{ day: 0, value: 0 }, ...daily.map((amount, i) => ({ day: i + 1, value: (value += Number.isFinite(amount) ? amount : 0) }))];
};

export function routeModel({ days, daily, previousDaily, budget, current, planned = [], later = 0 }: RouteInput): RouteModel {
  const flown = running((daily.length ? daily : [0]).slice(0, days));
  const today = flown.length - 1, spent = flown[today].value;
  const previous = previousDaily.some((v) => v > 0) ? running(previousDaily.slice(0, days)) : [];
  const fixedLeft = current && budget ? Math.max(0, budget.fixedLeft + later) : 0;
  const left = budget ? budget.total - spent - fixedLeft : 0;
  // 圖上的「超出」和主數字用同一個判斷，才不會一個月出現兩種超出的金額。
  const { status, excess } = budgetStatus({ expense: spent + (current ? later : 0), budget: budget && { total: budget.total, left }, current });

  const plan: RouteDay[] = [];
  if (budget && current && today < days) {
    let room = fixedLeft;
    const fixed = planned.map(({ day, amount }) => {
      const take = Math.min(room, Math.max(0, amount));
      room -= take;
      return { day: Math.min(days, Math.max(today + 1, day)), amount: take };
    });
    const even = Math.max(0, left) + room;   // 還能花的錢與不知道日期的固定支出，平均放進剩下幾天
    for (let day = today; day <= days; day += 1) {
      const due = fixed.reduce((sum, item) => sum + (item.day <= day ? item.amount : 0), 0);
      plan.push({ day, value: spent + (even * (day - today)) / (days - today) + due });
    }
  }
  const end = plan.at(-1)?.value ?? spent;
  const most = Math.max(budget?.total ?? 0, end, ...flown.map((d) => d.value), ...previous.map((d) => d.value));
  // 終點剛好是預算時，圓圈貼著最上緣；其他情況留一點天空。
  const top = budget && most <= budget.total ? budget.total : most * 1.06;
  return { days, today, current, spent, flown, previous, plan, budget: budget && { ...budget, fixedLeft, left }, status, excess, top: top > 0 ? top : 1 };
}

// ── 座標與標籤 ───────────────────────────────────────────────────

export interface RouteText { budget?: string; over?: string; today?: string; versus?: string; previous?: string; day: (day: number) => string; tick?: (value: number) => string }

export interface RouteSize {
  width: number;
  /** 航線本身的高度，不含上面放標籤的空間與下面的長條。 */
  height: number;
  /** 最上面留給「預算」標籤的空間。 */
  head: number;
  plane: number;
  /** 字級倍數。系統字級 200% 時是 2。 */
  zoom: number;
  compact: boolean;
  /** 圖和上面那行字重疊時，那行字佔的範圍，標籤要避開。 */
  avoid?: Box;
}

export interface PlacedText { id: string; x: number; y: number; anchor: 'start' | 'middle' | 'end'; lines: string[]; box: Box }

export interface RouteLayout {
  ground: number;
  flown: Point[];
  previous: Point[];
  plan: Point[];
  plane: { x: number; y: number; tilt: number } | null;
  /** 航線終點：預算內是月底的預算，其他情況是線的末端。 */
  goal: { x: number; y: number } | null;
  /** 橫的預算線。預算內的本月不畫，因為終點就是預算。 */
  budgetY: number | null;
  ticks: number[];
  x: (day: number) => number;
  y: (value: number) => number;
  labels: PlacedText[];
}

const FONT = 13, LINE = 18;

export function routeLayout(model: RouteModel, size: RouteSize, text: RouteText, ticks: readonly number[] = []): RouteLayout {
  const { width, height, head, plane: planeSize, zoom, compact } = size;
  const ground = head + height;
  const x = (day: number) => (day / model.days) * width;
  const y = (value: number) => ground - (value / model.top) * height;
  const at = (list: readonly RouteDay[]) => list.map((d): Point => [x(d.day), y(d.value)]);
  const flown = at(model.flown), previous = at(model.previous), plan = at(model.plan);
  const [px, py] = flown[flown.length - 1];
  const budgetY = model.budget && (!model.current || model.status !== 'ok') ? y(model.budget.total) : null;
  const goal = model.budget && model.current && model.status === 'ok' && model.today < model.days
    ? { x: width, y: y(model.budget.total) } : null;

  let plane: RouteLayout['plane'] = null;
  if (model.current) {
    // 機頭朝接下來兩天的方向。沒有預算就看最近三天的走勢。
    const from = plan.length > 1 ? plan[0] : flown[Math.max(0, flown.length - 4)];
    const to = plan.length > 1 ? plan[Math.min(2, plan.length - 1)] : flown[flown.length - 1];
    const angle = (Math.atan2(to[1] - from[1], to[0] - from[0]) * 180) / Math.PI;
    plane = { x: px, y: Math.min(py, ground - planeSize * 0.4), tilt: Math.max(-32, Math.min(16, angle)) };
  }

  const font = FONT * zoom, line = LINE * zoom, wide = (s: string) => textWidth(s, font);
  type Data = Pick<PlacedText, 'anchor' | 'lines'>;
  const box = (lines: string[], anchor: PlacedText['anchor'], ax: number, topY: number): Box & { data: Data } => {
    const w = Math.max(...lines.map(wide));
    return { x: anchor === 'end' ? ax - w : anchor === 'middle' ? ax - w / 2 : ax, y: topY, w, h: line * lines.length, data: { anchor, lines } };
  };
  const labels: Label<Data>[] = [];
  const add = (id: string, spots: (Box & { data: Data })[]) => spots.length && labels.push({ id, spots });

  if (text.over && budgetY !== null) {
    // 超出的標籤有底色，框要比字大一點。
    const [ex, ey] = plan.length && model.status !== 'ok' && model.spent <= (model.budget?.total ?? 0) ? plan[plan.length - 1] : flown[flown.length - 1];
    const pill = (anchor: 'start' | 'end', ax: number, topY: number) => {
      const b = box([text.over!], anchor, ax, topY);
      return { ...b, x: b.x - (anchor === 'end' ? 16 * zoom : 0), w: b.w + 16 * zoom, h: line + 6 * zoom };
    };
    const h = line + 6 * zoom, away = planeSize * 0.62;
    add('over', [
      pill('end', ex, ey - away - h), pill('end', ex - away - 4, ey - h * 0.8), pill('end', Math.min(width, ex + 40 * zoom), ey - away - h),
      pill('start', ex + away, ey - h / 2), pill('end', ex - away, budgetY + 6), pill('end', width, budgetY + 6), pill('start', Math.max(0, ex + away), budgetY + 6), pill('start', 0, 0),
    ]);
  }
  if (text.budget && model.budget) {
    if (goal) add('budget', [box([text.budget], 'end', width, goal.y - 10 - line), box([text.budget], 'end', width - 16, goal.y - line * 0.6), box([text.budget], 'end', width, goal.y + 12)]);
    else if (budgetY !== null) add('budget', [box([text.budget], 'start', 0, budgetY - line - 4), box([text.budget], 'start', 0, budgetY + 5), box([text.budget], 'end', width, budgetY - line - 4), box([text.budget], 'end', width, budgetY + 5)]);
    else add('budget', [box([text.budget], 'end', width, y(model.budget.total) - line - 10)]);
  }
  if (model.current && text.today) {
    const pairs = [text.versus ? [text.today, text.versus] : null, [text.today]].filter((v): v is string[] => v !== null);
    add('today', pairs.flatMap((lines) => {
      const topY = ground - 6 * zoom - line * lines.length;
      return [box(lines, 'end', px - 10, topY), box(lines, 'start', px + 10, topY)];
    }));
  }
  if (text.previous && previous.length) {
    const end = previous[previous.length - 1];
    const along = [0.86, 0.7, 0.55, 0.4, 0.25].map((part) => previous[Math.round(part * (previous.length - 1))]);
    const edge = width - end[0] < 40 * zoom ? width : end[0] + 14;
    add('previous', [
      box([text.previous], 'end', edge, end[1] + 9), box([text.previous], 'end', edge, end[1] - line - 6),
      ...along.flatMap(([ax, ay]) => [box([text.previous!], 'middle', ax + 14, ay + 9), box([text.previous!], 'middle', ax - 14, ay - line - 6)]),
    ]);
  }
  const floor = ground - 6 * zoom - line;
  add('last', [box([text.day(model.days)], 'end', width, floor)]);
  if (!compact) {
    for (const [i, tick] of ticks.entries()) if (text.tick && tick > 0) add(`tick${i}`, [box([text.tick(tick)], 'start', 0, y(tick) - line - 2), box([text.tick(tick)], 'start', 0, y(tick) + 3)]);
    for (const day of [8, 15, 22]) add(`day${day}`, [box([text.day(day)], 'middle', x(day), floor)]);
  }

  const blocks: Box[] = size.avoid ? [size.avoid] : [];
  if (plane) blocks.push({ x: plane.x - planeSize / 2, y: plane.y - planeSize / 2, w: planeSize, h: planeSize });
  if (goal) blocks.push({ x: goal.x - 9, y: goal.y - 9, w: 18, h: 18 });
  const lines: Point[][] = [flown, previous, plan];
  if (budgetY !== null) lines.push([[0, budgetY], [width, budgetY]]);
  if (plane) lines.push([[px, plane.y], [px, ground]]);
  const placed = placeLabels(labels, { bounds: { x: -1, y: 0, w: width + 2, h: ground }, lines, blocks, gap: 6 });
  // 標籤旁邊還有日期刻度時，今天的直線不能從日期中間穿過去。
  for (const [id, b] of placed) if (id.startsWith('day') && plane && crosses([px, 0], [px, ground], b)) placed.delete(id);

  return {
    ground, flown, previous, plan, plane, goal, budgetY, x, y, ticks: [...ticks],
    labels: [...placed].map(([id, b]) => {
      const { anchor, lines: rows } = b.data!;
      return { id, anchor, lines: rows, box: b, y: b.y, x: anchor === 'end' ? b.x + b.w : anchor === 'middle' ? b.x + b.w / 2 : b.x };
    }),
  };
}
