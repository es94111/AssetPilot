'use client';

import Link from 'next/link';
import { useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { budgetStatus, type RouteInput } from '@/lib/chartRoute';
import { textWidth } from '@/lib/chartScale';
import { TableToggle } from './ChartFrame';
import { formatMoney, formatShort, MASK } from './format';
import { Live } from '@/components/ui/Live';
import { useBox, useLate } from './hooks';
import { Route } from './Route';
import { SkyStage, useStage, useStageContent } from './Sky';
import styles from './sky.module.css';

/** 首頁主視覺要的資料，欄位和 GET /api/home 相同，可以整包傳進來。 */
export interface SkyHeroData {
  yearMonth: string;
  current: boolean;
  /** 以前記過帳。這個月還沒記時，不必再說「記下第一筆」。 */
  started?: boolean;
  daysInMonth: number;
  daysLeft: number;
  income: number;
  expense: number;
  net: number;
  /** expense 裡日期在今天之後的部分，不在 daily 裡。 */
  expenseAfterToday?: number;
  budget: { total: number; fixedLeft: number; left: number; perDay: number | null } | null;
  previous: { expense: number } | null;
  daily: readonly number[];
  previousDaily: readonly number[];
  /** 用來把固定支出放在真正的扣款日。沒有就平均分配。 */
  upcoming?: { items: readonly { kind: string; date: string; type: string; amount: number }[] };
}

export interface SkyHeroProps {
  /** 讀取中或失敗時給 null。 */
  data: SkyHeroData | null;
  /** 帳本時區現在幾點。放在 SkyStage 裡時由 SkyStage 決定，不用給。 */
  hour?: number;
  state?: 'ready' | 'loading' | 'error';
  onRetry?: () => void;
  /** 隱藏金額，整合時接全站設定。 */
  hidden?: boolean;
  /** 沒有設預算時，那句話連到哪裡。不給就只顯示文字（唯讀帳本）。 */
  budgetHref?: string;
  /** 唯讀的帳本。沒有紀錄時不要叫人記帳。 */
  readOnly?: boolean;
  /** 標題那一列的右邊，例如手機的月份箭頭。 */
  corner?: ReactNode;
  /** 正在換月份，data 還是上一個月的：內容淡一點、不能按。corner 照樣能按，才能連按好幾個月。 */
  stale?: boolean;
  /** 超出預算時「看是哪些分類」連到哪裡。 */
  categoriesHref?: string;
  /** 完全沒有資料的帳本：沒有航線可以畫，只留數字和那句話，下面的卡片才看得到。 */
  bare?: boolean;
  /** 右上角的收入、支出連到哪裡，不給就只顯示文字。 */
  incomeHref?: string;
  expenseHref?: string;
}

/** 首頁最上面：還能花多少、航線、預算長條。單獨使用時自己帶天空；要讓天空鋪到頂欄與右欄後面，外面包 SkyStage。 */
export function SkyHero({ hour = 12, ...props }: SkyHeroProps) {
  return useStage() ? <Hero {...props} /> : <SkyStage hour={hour} className={styles.alone}><Hero {...props} /></SkyStage>;
}

/** 把文案裡的 {名稱} 換成粗體的數字。 */
function rich(text: string, values: Record<string, ReactNode>) {
  return text.split(/(\{\w+\})/).map((part, i) => (part.startsWith('{') ? <b key={i}>{values[part.slice(1, -1)]}</b> : part));
}
const fill = (text: string, values: Record<string, string>) => text.replace(/\{(\w+)\}/g, (_, key: string) => values[key] ?? '');

function Hero({ data, state = data ? 'ready' : 'loading', onRetry, hidden = false, budgetHref, readOnly = false, corner, stale = false, bare = false, categoriesHref, incomeHref, expenseHref }: Omit<SkyHeroProps, 'hour'>) {
  const { t } = useT();
  const content = useStageContent();
  const { ref, width, zoom } = useBox<HTMLDivElement>();
  const [asTable, setAsTable] = useState(false);
  const late = useLate(state === 'loading');
  const money = (value: number) => (hidden ? MASK : formatMoney(value));

  if (!data || state !== 'ready') {
    return (
      <div ref={content} className={styles.hero}>
        {state === 'error' ? (
          <div className={styles.wait} role="alert" data-quiet>
            <p className={styles.title}>{t('ui.chart.errorTitle')}</p><p className={styles.say}>{t('ui.chart.errorBody')}</p>
            {onRetry && <button type="button" className={styles.retry} onClick={onRetry}>{t('ui.chart.retry')}</button>}
          </div>
        ) : (
          <div className={styles.wait} role="status" aria-busy="true" data-late={late || undefined}><span className="sr-only">{t('ui.chart.loading')}</span><i /><i /><i /><i />{corner && <div className={styles.corner}>{corner}</div>}</div>
        )}
      </div>
    );
  }

  const month = Number(data.yearMonth.slice(5, 7)), { budget, current } = data;
  const input: RouteInput = {
    days: data.daysInMonth, daily: data.daily, previousDaily: data.previousDaily, current,
    // 先記好的未來支出和固定支出一樣，還沒到那一天，但已經不能花了。
    budget, later: data.expenseAfterToday,
    planned: data.upcoming?.items.filter((i) => i.kind === 'recurring' && i.type === 'expense' && i.date.startsWith(data.yearMonth)).map((i) => ({ day: Number(i.date.slice(8, 10)), amount: i.amount })),
  };
  const { status, excess } = budgetStatus(data);
  const wide = width >= 560, over = status === 'over' || status === 'tight';

  // ── 主數字與那句話 ──
  let title: string, main: number, say: string, values: Record<string, string> = {}, href: string | undefined;
  if (!current) {
    title = t('ui.route.monthBalance', { month }); main = data.net;
    say = !budget ? t('ui.route.pastPlain') : over ? t('ui.route.pastOver') : t('ui.route.pastUnder');
    values = { amount: budget ? money(over ? excess : budget.total - data.expense) : '' };
  } else if (!budget) {
    title = t('ui.route.balance'); main = data.net; href = budgetHref;
    // 檢視者不能設定預算，也不能記帳，不要叫他去做。
    say = data.income || data.expense ? t(readOnly ? 'ui.route.soFar' : 'ui.route.setBudget') : t(readOnly || data.started ? 'ui.route.noEntry' : 'ui.route.firstEntry');
    if (!data.income && !data.expense) href = undefined;
  } else if (over) {
    title = t(status === 'over' ? 'ui.route.overTitle' : 'ui.route.willOverTitle'); main = excess; href = categoriesHref;
    say = t('ui.route.whichCategories');
  } else {
    title = t('ui.route.monthLeft', { month }); main = budget.left;
    say = budget.perDay === null ? t('ui.route.daysLeft') : t('ui.route.perDay');
    values = { amount: money(budget.perDay ?? 0), days: String(data.daysLeft) };
  }
  const plain = fill(say, values);
  const line = <p className={styles.say}>{href ? <Link href={href}>{plain}<span aria-hidden="true"> ›</span></Link> : rich(say, values)}</p>;

  // ── 主數字的字級：放不下先縮小，再改用「萬」 ──
  const flows = [[t('ui.chart.income'), data.income, incomeHref], [t('ui.chart.expense'), data.expense, expenseHref], [t('ui.chart.net'), data.net, undefined]] as const;
  const flowText = flows.map(([, v]) => money(v)), flowWidth = flowText.reduce((sum, s) => sum + Math.max(textWidth(s, 18 * zoom), 26 * zoom) + 28, 0);
  const beside = wide && flowWidth < width * 0.56;
  const digits = money(main), room = beside ? width - flowWidth - 12 : width;
  const fits = (px: number, text: string) => (textWidth(text, px) + px * 1.05) * zoom <= room;
  const whole = [wide ? 72 : 52, 52, 34].find((px) => fits(px, digits)), short = formatShort(main);
  const shown = whole ? digits : short, size = whole ?? (fits(34, short) ? 34 : 26);

  return (
    <div ref={content} className={styles.hero}>
      <div ref={ref} className={styles.measure}>
        <div className={styles.top} data-beside={beside || undefined}>
          <div className={styles.main}>
            <div className={styles.titleRow}><h2 className={styles.title} inert={stale} data-quiet>{title}</h2>{corner}</div>
            <p className={styles.big} inert={stale} data-size={size} data-quiet title={whole ? undefined : digits}><Live value={main} of={`${data.yearMonth}${title}`}><span className={styles.currency}>NT$</span>{shown}</Live></p>
          </div>
          {wide && !bare && <dl className={styles.flows} inert={stale} data-quiet>{flows.map(([name, , to], i) => <div key={name}><dt>{name}</dt><dd>{to ? <Link href={to} aria-label={`${name} ${flowText[i]}`}>{flowText[i]}</Link> : flowText[i]}</dd></div>)}</dl>}
        </div>
        {bare ? line : <div className={styles.rest} inert={stale}>
          <Route key={data.yearMonth} {...input} month={month} previousExpense={data.previous && data.previousDaily.some((v) => v > 0) ? data.previous.expense : null} hidden={hidden} idle={line} idleText={plain} asTable={asTable} />
          <div className={styles.legend} data-quiet>
            <div className={styles.legendText}><span>{t('ui.route.spent')} <b>{money(data.expense)}</b></span>
            <span className={styles.legendEnd}>
              {budget && current && budget.fixedLeft > 0 && <span>{t(over ? 'ui.route.fixedAhead' : 'ui.route.fixed')} <b>{money(budget.fixedLeft)}</b></span>}
              {budget && current && !over && wide && <span>{t('ui.route.canSpendShort')} <b>{money(budget.left)}</b></span>}
              {budget && (over || !current) && <span>{t('ui.route.budgetShort')} <b>{money(budget.total)}</b></span>}
              {!budget && !wide && <span>{t('ui.chart.income')} <b>{money(data.income)}</b></span>}
            </span></div>
            <TableToggle small on={asTable} onChange={setAsTable} />
          </div>
        </div>}
      </div>
    </div>
  );
}
