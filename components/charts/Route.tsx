'use client';

import { useId, useMemo, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { previousName, routeLayout, routeModel, type RouteInput } from '@/lib/chartRoute';
import { linePath, monotonePath, niceTicks, textWidth, type Point } from '@/lib/chartScale';
import { DataTable, Readout, type ReadoutItem, type TableData } from './ChartFrame';
import { axisLabels, formatMoney, formatShort, MASK } from './format';
import { useBox, useEntrance, useScrub } from './hooks';
import { Plane } from './Plane';
import styles from './sky.module.css';

export interface RouteProps extends RouteInput {
  /** 幾月，1～12。 */
  month: number;
  /** 上個月同期花多少，用來寫「比上月同期少花」。沒有資料給 null。 */
  previousExpense: number | null;
  hidden?: boolean;
  /** 沒有在拖曳時，數值那一行要顯示什麼，例如「平均每天約 910，還有 8 天」。 */
  idle?: ReactNode;
  /** idle 的純文字，用來判斷「預算」標籤能不能放在同一行。 */
  idleText?: string;
  asTable?: boolean;
}

const BAR = 10, TODAY_TAIL = 5;

/**
 * 本月累計花費的航線。實線是本月、虛線是上月、點線是照預算飛到月底；飛機停在今天，直線接到下面的預算長條。
 * 要放在有 data-sky 的容器裡（SkyStage 或 SkyHero）。
 */
export function Route({ month, previousExpense, hidden = false, idle, idleText = '', asTable = false, ...input }: RouteProps) {
  const { t } = useT();
  const { ref, width, zoom } = useBox<HTMLDivElement>();
  const entering = useEntrance(width > 0);
  const id = useId();
  const { days, daily, previousDaily, budget, current, planned, later } = input;
  const model = useMemo(() => routeModel({ days, daily, previousDaily, budget, current, planned, later }), [days, daily, previousDaily, budget, current, planned, later]);
  const money = (value: number) => (hidden ? MASK : formatMoney(value));
  const short = (value: number) => (hidden ? MASK : formatShort(value));
  const compact = width < 600 * Math.min(zoom, 1.25);
  const amber = model.status === 'over' || model.status === 'tight';
  const { excess } = model;

  const before = previousName(t, month, current);

  const versus = previousExpense === null || !model.previous.length || !current ? '' : (() => {
    const gap = Math.round(model.spent - previousExpense);
    return gap === 0 ? t('ui.route.versusSame') : t(gap < 0 ? 'ui.route.versusLess' : 'ui.route.versusMore', { amount: money(Math.abs(gap)) });
  })();
  const budgetText = model.budget ? t('ui.route.budget', { amount: money(model.budget.total) }) : '';

  // 「預算」標籤和上面那行字放得進同一行就共用空間，手機可以少一行。
  const label = 18 * zoom, base = Math.round((compact ? 114 : 176) + (zoom - 1) * (compact ? 72 : 60));
  const head = Math.round(model.budget ? label + 14 : 12), plane = Math.round((compact ? 34 : 38) * Math.min(zoom, 1.25));
  const shares = model.status === 'ok' && current && textWidth(idleText, 16 * zoom) + textWidth(budgetText, 13 * zoom) + 24 < width;
  // 電腦版左上角通常是空的，航線再往上移，終點和那行字同高。左邊的線太高、會碰到字時就不移。
  const words = Math.max(textWidth(idleText, 16 * zoom), 300 * zoom) + 16, raised = head + Math.round(12 * zoom), tall = base + 20;
  const clear = [model.flown, model.previous, model.plan].every((list) => list.every((d) => (d.day / days) * width > words || head + tall * (1 - d.value / model.top) - raised > 14));
  const high = shares && !compact && clear;
  const lift = high ? raised : shares ? Math.round(label) : 0, height = high ? tall : base;

  const layout = useMemo(() => {
    if (!width) return null;
    const ticks = compact || hidden ? [] : niceTicks(0, model.top, { count: 3, zero: true, integer: true }).filter((v) => v > 0 && v <= model.top * 0.97);
    const names = new Map(axisLabels(ticks).map((name, i) => [ticks[i], name]));
    return routeLayout(model, { width, height, head, plane, zoom, compact, avoid: high ? { x: 0, y: 0, w: words - 16, h: raised } : undefined }, {
      budget: budgetText, over: amber && excess > 0 ? t(model.status === 'over' ? 'ui.route.over' : 'ui.route.willOver', { amount: money(excess) }) : undefined,
      today: t('ui.route.today'), versus: versus || undefined, previous: before,
      day: (day) => t('ui.route.day', { day }), tick: (value) => names.get(value) ?? '',
    }, ticks);
  }, [width, zoom, compact, model, height, head, plane, high, raised, words, budgetText, versus, before, amber, excess, hidden, t]);

  const { active, handlers } = useScrub({ count: days, rest: Math.max(0, model.today - 1), locate: (px) => (width ? Math.round((px / width) * days) - 1 : null) });
  const value = (list: { day: number; value: number }[], day: number) => list.find((d) => d.day === day)?.value ?? null;
  const read = (day: number, write: (value: number) => string) => {
    const mine = value(model.flown, day), last = value(model.previous, day), ahead = day > model.today && model.status === 'ok' ? value(model.plan, day) : null;
    const items: ReadoutItem[] = [];
    if (mine !== null) items.push({ label: t('ui.route.total'), value: write(mine) });
    if (ahead !== null) items.push({ label: t('ui.route.upTo'), value: write(ahead) });
    if (last !== null) items.push({ label: before, value: write(last), tone: 'soft' });
    return items;
  };
  const title = (day: number) => `${month}/${day}`;
  const row = (day: number) => {
    // 九位數在手機上放不下時改用「萬」，表格裡仍有完整數字。
    const full = read(day, money), room = width - 24;
    const wide = full.reduce((sum, item) => sum + textWidth(`${item.label} ${item.value}`, 15 * zoom) + 14, textWidth(title(day), 15 * zoom));
    return wide <= room ? full : read(day, short);
  };
  const day = (active ?? Math.max(0, model.today - 1)) + 1;
  const speak = (at: number) => { const items = read(at, money); return `${t('ui.route.date', { month, day: at })}，${items.length ? items.map((i) => `${i.label} ${i.value}`).join('，') : t('ui.chart.missing')}`; };
  const summary = [
    t('ui.route.summary', { month, amount: money(model.spent) }), versus,
    model.budget && budgetText,
    model.budget && (excess > 0 ? t(model.status === 'over' ? 'ui.route.over' : 'ui.route.willOver', { amount: money(excess) }) : current ? t('ui.route.canSpend', { amount: money(model.budget.left) }) : ''),
  ].filter(Boolean).join('，');
  const table: TableData = {
    caption: t('ui.route.table', { month }), head: [t('ui.chart.date'), t('ui.route.oneDay'), t('ui.route.total'), t('ui.route.previousTotal', { month: before })],
    rows: Array.from({ length: Math.max(model.today, model.previous.length - 1) }, (_, i) => i + 1).map((d) => {
      const mine = value(model.flown, d), last = value(model.previous, d);
      return { key: String(d), cells: [title(d), mine === null ? t('ui.chart.notYet') : money(daily[d - 1] ?? 0), mine === null ? t('ui.chart.notYet') : money(mine), last === null ? t('ui.chart.missing') : money(last)] };
    }),
  };

  const total = layout ? layout.ground + BAR + TODAY_TAIL : height + head + BAR + TODAY_TAIL;
  const curve = layout && { flown: monotonePath(layout.flown), previous: monotonePath(layout.previous), plan: monotonePath(layout.plan) };
  const overY = layout?.budgetY ?? null;
  const today = layout?.plane;

  return (
    <div ref={ref} className={styles.route}>
      <div className={styles.readout}>
        <div data-off={active === null ? undefined : ''} data-quiet>{idle}</div>
        {active !== null && <Readout title={title(day)} items={row(day)} />}
      </div>
      {asTable ? <DataTable data={table} height={total - lift} /> : (
        <div
          className={styles.flight} data-flight style={{ height: total, marginTop: -lift }} role="slider" tabIndex={0}
          aria-label={summary} aria-valuemin={1} aria-valuemax={days} aria-valuenow={day} aria-valuetext={speak(day)} {...handlers}
        >
          {layout && curve && (
            <svg width={width} height={total} aria-hidden="true">
              <defs>
                <linearGradient id={`${id}trail`} x1="0" x2="0" y1={head} y2={layout.ground} gradientUnits="userSpaceOnUse"><stop offset="0" stopColor="var(--route)" stopOpacity=".09" /><stop offset="1" stopColor="var(--route)" stopOpacity="0" /></linearGradient>
                <clipPath id={`${id}bar`}><rect x="0" y={layout.ground} width={width} height={BAR} rx={BAR / 2} /></clipPath>
                <pattern id={`${id}kept`} width="5" height="5" patternUnits="userSpaceOnUse" patternTransform="rotate(28)"><rect width="2" height="5" fill="var(--route-soft)" /></pattern>
                <pattern id={`${id}over`} width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(28)"><rect width="6" height="6" fill="var(--sky-warn)" /><rect width="1.5" height="6" fill="var(--plane-body)" opacity=".5" /></pattern>
                {overY !== null && <><clipPath id={`${id}above`}><rect x="-6" y="-6" width={width + 12} height={Math.max(0, overY + 6)} /></clipPath><clipPath id={`${id}below`}><rect x="-6" y={overY} width={width + 12} height={total} /></clipPath></>}
              </defs>
              {layout.ticks.map((tick) => <line key={tick} x1="0" x2={width} y1={layout.y(tick)} y2={layout.y(tick)} className={styles.grid} />)}
              {overY !== null && <line x1="0" x2={width} y1={overY} y2={overY} className={styles.limit} />}
              <g className={entering ? styles.takeoff : undefined}>
                {curve.flown && <path d={`${curve.flown}L${layout.flown[layout.flown.length - 1][0]} ${layout.ground}L0 ${layout.ground}Z`} fill={`url(#${id}trail)`} />}
                {curve.previous && <path d={curve.previous} className={styles.previous} />}
                {overY === null ? <Track flown={curve.flown} plan={curve.plan} compact={compact} /> : (
                  <>
                    <g clipPath={`url(#${id}below)`}><Track flown={curve.flown} plan={curve.plan} compact={compact} /></g>
                    <g clipPath={`url(#${id}above)`} className={amber || model.spent > (model.budget?.total ?? Infinity) ? styles.amber : undefined}><Track flown={curve.flown} plan={curve.plan} compact={compact} /></g>
                  </>
                )}
              </g>
              <Ground model={model} width={width} y={layout.ground} id={id} />
              {today && <line x1={today.x} x2={today.x} y1={Math.min(today.y + plane / 2, layout.ground)} y2={layout.ground + BAR + TODAY_TAIL} className={styles.today} />}
              {layout.goal && <circle cx={layout.goal.x} cy={layout.goal.y} r="5" className={styles.goal} />}
              {!today && <End at={layout.flown[layout.flown.length - 1]} amber={model.budget !== null && model.spent > model.budget.total} />}
              {layout.labels.map((l) => {
                const size = l.box.h / l.lines.length;
                return (
                  <g key={l.id} data-label={l.id} className={active !== null && ((l.id === 'budget' && lift > 0) || l.id === 'today') ? styles.gone : undefined}>
                    {l.id === 'over' && <rect x={l.box.x} y={l.box.y} width={l.box.w} height={l.box.h} rx={l.box.h / 2} className={styles.pill} />}
                    {l.lines.map((text, i) => (
                      <text key={text} x={l.id === 'over' ? l.box.x + l.box.w / 2 : l.x} y={l.y + size * (i + 0.5)} dy=".35em" textAnchor={l.id === 'over' ? 'middle' : l.anchor} className={l.id === 'budget' || l.id === 'over' || (l.id === 'today' && i === 0) ? styles.strong : undefined} data-over={l.id === 'over' ? '' : undefined}>{text}</text>
                    ))}
                  </g>
                );
              })}
              {active !== null && <Cursor x={layout.x(day)} top={lift ? lift + 2 : head * 0.4} ground={layout.ground} mine={value(model.flown, day)} last={value(model.previous, day)} y={layout.y} />}
              {today && <g transform={`translate(${today.x.toFixed(2)} ${today.y.toFixed(2)}) rotate(${today.tilt.toFixed(1)}) scale(${plane / 48}) translate(-24 -24)`}><Plane /></g>}
            </svg>
          )}
        </div>
      )}
    </div>
  );
}

function Track({ flown, plan, compact }: { flown: string; plan: string; compact: boolean }) {
  const width = compact ? 2.5 : 3;
  return (
    <>
      {plan && <path d={plan} className={styles.plan} strokeWidth={width} strokeDasharray={`0.1 ${compact ? 7 : 8}`} />}
      {flown && <path d={flown} className={styles.flown} strokeWidth={width} />}
    </>
  );
}

/** 過去的月份沒有飛機，線尾放一個圓點。 */
const End = ({ at: [x, y], amber }: { at: Point; amber: boolean }) => <circle cx={x} cy={y} r="5" className={amber ? styles.endOver : styles.end} />;

/** 地平線，也就是預算長條：實心是已花，斜線是還沒扣的固定支出，琥珀色是超出的部分。 */
function Ground({ model, width, y, id }: { model: ReturnType<typeof routeModel>; width: number; y: number; id: string }) {
  if (!model.budget) return <rect x="0" y={y} width={width} height="2" rx="1" className={styles.horizon} />;
  const { total, fixedLeft } = model.budget, spent = Math.max(0, model.spent), all = Math.max(total, spent + fixedLeft, 1);
  const px = (value: number) => (value / all) * width, inside = Math.min(spent, total);
  return (
    <g>
      <g clipPath={`url(#${id}bar)`}>
        <rect x="0" y={y} width={width} height={BAR} className={styles.track} />
        <rect x="0" y={y} width={px(inside)} height={BAR} className={styles.done} />
        {spent > total && <rect x={px(total) + 2} y={y} width={Math.max(0, px(spent) - px(total) - 2)} height={BAR} fill={`url(#${id}over)`} />}
        {fixedLeft > 0 && <rect x={px(spent) + 2} y={y} width={Math.max(0, px(spent + fixedLeft) - px(spent) - 2)} height={BAR} fill={`url(#${id}kept)`} />}
      </g>
      {all > total && <line x1={px(total)} x2={px(total)} y1={y - 3} y2={y + BAR + 3} className={styles.limitTick} />}
    </g>
  );
}

function Cursor({ x, top, ground, mine, last, y }: { x: number; top: number; ground: number; mine: number | null; last: number | null; y: (value: number) => number }) {
  return (
    <g>
      <path d={linePath([[x, top], [x, ground]])} className={styles.cursor} />
      {last !== null && <circle cx={x} cy={y(last)} r="3.5" className={styles.cursorLast} />}
      {mine !== null && <circle cx={x} cy={y(mine)} r="6" className={styles.cursorMine} />}
    </g>
  );
}
