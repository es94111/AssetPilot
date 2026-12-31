'use client';

import { SlidersHorizontal } from 'lucide-react';
import { useRouter, useSearchParams } from 'next/navigation';
import { useEffect, useRef, useState, useSyncExternalStore, type ReactNode } from 'react';
import { SkyBackdrop, SkyHero, SkyProvider } from '@/components/charts';
import { useHomeNews } from '@/components/features/ledgers/invites/useHomeNews';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader, { MonthSwitch, type PageMonth } from '@/components/layout/PageHeader';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { rememberTodo } from '@/components/layout/useTodo';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { ListMotion } from '@/components/ui/ListMotion';
import { homeColumns, visibleModules, type HomeModule } from '@/lib/dashboardPreferences';
import { useHandover } from '@/hooks/useHandover';
import { useHideAmounts } from '@/lib/displayPreferences';
import { skyAt } from '@/lib/generated/design';
import { partsInTz } from '@/lib/userTime';
import type { HomeData, NetWorthHistory } from '@/types/api';
import { DailySpend } from './DailySpend';
import { EditBar, EditStack } from './EditHome';
import { Goals } from './Goals';
import styles from './home.module.css';
import { Invest } from './Invest';
import { monthRange, transactionsHref } from './links';
import { ModuleBoundary } from './ModuleShell';
import { Balance, NetWorth } from './NetWorth';
import { clock, Stale, Todo } from './Notices';
import { Recent } from './Recent';
import { Spending } from './Spending';
import { StartCard } from './start/StartCard';
import { usePutAway } from './start/usePutAway';
import { Upcoming } from './Upcoming';
import { useHomeData } from './useHomeData';
import { useHomeLayout } from './useHomeLayout';
import { Welcome } from './Welcome';

/** 平板以上分兩欄，條件和外框的樣式相同。 */
const WIDE = '((min-width: 37.5em) and (min-height: 480px)) or (min-width: 75em)';
/** 寬螢幕，和 home.module.css 的 108em 相同。 */
const ROOMY = '(min-width: 108em)';
const watch = (query: string) => (notify: () => void) => {
  const media = window.matchMedia(query);
  media.addEventListener('change', notify);
  return () => media.removeEventListener('change', notify);
};
const subscribeWide = watch(WIDE), subscribeRoomy = watch(ROOMY);
const never = () => () => {};

/** 帳本時區現在幾點、哪個月。網頁是預先產生的，要等瀏覽器接手才知道。 */
function useNow(timezone: string) {
  const text = useSyncExternalStore(never, () => {
    const now = partsInTz(timezone || Intl.DateTimeFormat().resolvedOptions().timeZone, null);
    return `${now.year}-${String(now.month).padStart(2, '0')}|${now.hour + Math.floor(now.minute / 15) / 4}`;
  }, () => '|12');
  const [month, hour] = text.split('|');
  return { month, hour: Number(hour) };
}

/** 完全沒有資料：沒記過帳，也沒有餘額或排定的收支。隔很久才回來的人不算，不然看起來像帳不見了。 */
const isNew = (home: HomeData) => home.current && !home.started && !home.recent.length && !home.previous?.income && !home.previous?.expense
  && !home.upcoming.items.length && !home.netWorth.total && !home.netWorth.cash && !home.netWorth.stocks && !home.netWorth.debt
  && !home.netWorth.unpricedStocks && !home.netWorth.missingRates.length;

function Frame({ hour, month, children }: { hour: number; month: PageMonth; children: ReactNode }) {
  const { t } = useT();
  return (
    <SkyProvider>
      <div>
        <PageHeader title={t('ui.home.title')} hideTitleOnPhone sky={skyAt(hour)} backdrop={<SkyBackdrop hour={hour} />} month={month} />
        {children}
      </div>
    </SkyProvider>
  );
}

const SKELETON_MONTH: PageMonth = { value: '', onChange: () => {}, elsewhereOnPhone: true };

/** 網頁是預先產生的，不知道現在幾點。程式還沒載入時先用這一小段把天空換成對的時段，慢速網路才不會先看到一片白。 */
const FIRST_SKY = `<script>(() => {
  const now = new Date(), col = document.currentScript.closest('.shell-col');
  if (col) col.dataset.sky = document.documentElement.classList.contains('dark-mode') ? 'night' : (${skyAt})(now.getHours() + now.getMinutes() / 60);
})()</script>`;

/** 還沒讀到網址參數以前。和讀取中是同一個畫面，接手時不會跳。 */
export function HomeSkeleton() {
  const { hour } = useNow('');
  return (
    <Frame hour={hour} month={SKELETON_MONTH}>
      <div hidden suppressHydrationWarning dangerouslySetInnerHTML={{ __html: typeof window === 'undefined' ? FIRST_SKY : '' }} />
      <div className={styles.grid} data-columns="2">
        <div className={styles.hero}><SkyHero data={null} /></div>
        <div className={styles.notices}><div className={styles.phoneOnly}><Balance home={null} showWorth /></div></div>
        <div className={`${styles.stack} ${styles.left}`}><Recent home={null} month="" count={5} /><Spending home={null} month="" /></div>
        <div className={`${styles.stack} ${styles.right}`}><NetWorth home={null} history={NO_HISTORY} /><Upcoming home={null} /><DailySpend home={null} month="" /></div>
      </div>
    </Frame>
  );
}
const NO_HISTORY = { data: null, error: null, loading: true, at: 0, started: 0, recalled: false, reload: () => {} };

export default function HomeClient() {
  const { t } = useT();
  const router = useRouter();
  const requested = useSearchParams().get('month') ?? '';
  const { activeId, timezone, canWrite, readOnly } = useActiveLedger();
  const userId = useCurrentUser().user?.id;
  const [hidden] = useHideAmounts();
  const wide = useSyncExternalStore(subscribeWide, () => window.matchMedia(WIDE).matches, () => true);
  const roomy = useSyncExternalStore(subscribeRoomy, () => window.matchMedia(ROOMY).matches, () => false);
  const now = useNow(timezone);
  // 還沒到的月份沒有東西可看，改成本月。
  const future = now.month !== '' && requested > now.month;
  const month = !future && /^\d{4}-(0[1-9]|1[0-2])$/.test(requested) ? requested : '';
  useEffect(() => { if (future && activeId) router.replace('/dashboard', { scroll: false }); }, [activeId, future, router]);

  const home = useHomeData<HomeData>(month ? `/api/home?yearMonth=${month}` : '/api/home');
  // 換月份時，和月份無關的（總資產、接下來 7 天、版面）繼續顯示剛才的，不必整頁變成骨架。
  const [last, setLast] = useState(home.data);
  if (home.data && home.data !== last) setLast(home.data);
  const base = home.data ?? last;
  const { shown: seen, stale } = useHandover(home.data, !!home.error);
  const todo = home.recalled ? undefined : home.data?.todo;
  useEffect(() => { if (userId && activeId && todo) rememberTodo(userId, activeId, todo); }, [activeId, todo, userId]);
  const { layout, save } = useHomeLayout(base, home.started);
  const [arrived, setArrived] = useState(false);
  useEffect(() => { if (base) setArrived(true); }, [base]);
  const news = useHomeNews(arrived);
  const { away, putAway } = usePutAway(home.reload);
  const [editing, setEditing] = useState(false);
  const foot = useRef<HTMLElement>(null);
  const wasEditing = useRef(false);
  useEffect(() => {
    if (wasEditing.current && !editing) foot.current?.querySelector('button')?.focus({ preventScroll: true });
    wasEditing.current = editing;
  }, [editing]);

  const shown = editing ? layout.order : visibleModules(layout);
  const history = useHomeData<NetWorthHistory>(shown.includes('netWorth') && base ? '/api/net-worth?months=12' : null);
  const retry = () => { home.reload(); if (history.error) history.reload(); };

  const current = base?.today.slice(0, 7) ?? now.month;
  const viewing = month || home.data?.yearMonth || current;
  const hour = home.data && !home.recalled && !home.error ? home.data.hour : now.hour;
  const setMonth = (value: string) => router.push(value === current ? '/dashboard' : `/dashboard?month=${value}`, { scroll: false });
  const header: PageMonth = { value: viewing, onChange: setMonth, current: current || undefined, max: current || undefined };

  if (home.error && !home.data) {
    return <Frame hour={hour} month={header}><div className={styles.grid}>{news.cards}<LoadErrorState error={home.error} onRetry={home.reload} /></div></Frame>;
  }

  const fresh = seen !== null && isNew(seen);
  const start = !editing && seen?.start && !away.has(seen.start.name ?? '') ? seen.start : null;
  const range = viewing ? monthRange(viewing) : null;
  const render = (id: HomeModule) => {
    const parts: Record<HomeModule, () => ReactNode> = {
      recent: () => <Recent home={seen} month={viewing} count={wide ? 5 : 3} />,
      spending: () => <Spending home={seen} month={viewing} />,
      netWorth: () => <NetWorth home={base} history={history} />,
      upcoming: () => <Upcoming home={base} />,
      heatmap: () => <DailySpend home={seen} month={viewing} />,
      invest: () => <Invest />,
      goals: () => <Goals />,
    };
    return parts[id]();
  };
  const [left, right] = fresh ? [[], []] : wide ? homeColumns(shown) : [shown, []];
  const stack = (ids: HomeModule[]) => editing
    ? <EditStack modules={ids} layout={layout} suggested={base && (base.netWorth.stocks > 0 || base.netWorth.unpricedStocks > 0) ? 'invest' : undefined} onChange={save} render={render} />
    : ids.map((id) => <ModuleBoundary key={id} onRetry={retry}>{render(id)}</ModuleBoundary>);

  return (
    <Frame hour={hour} month={{ ...header, elsewhereOnPhone: true }}>
      <ListMotion version={`${news.version}${start?.card ?? ''}`} scope="home" className="contents"><div className={styles.grid} data-columns={right.length ? 2 : 1} data-home={home.data ? 'ready' : 'loading'} data-stale={stale || undefined}>
        <div className={styles.hero} data-home-hero="">
          <ModuleBoundary onRetry={retry}>
            <SkyHero
              data={seen} stale={stale} hidden={hidden} readOnly={readOnly} bare={fresh && !seen.budget} corner={<MonthSwitch {...header} compact />} budgetHref={canWrite ? '/finance/budget' : undefined} categoriesHref="/finance/budget"
              incomeHref={range ? transactionsHref(range, 'income') : undefined} expenseHref={range ? transactionsHref(range, 'expense') : undefined}
            />
          </ModuleBoundary>
        </div>
        <div className={styles.notices}>
          {news.cards}
          {!!home.error && <Stale error={home.error} at={home.at} timezone={timezone} onRetry={retry} />}
          {start && <ModuleBoundary onRetry={retry}><StartCard key={activeId} home={seen!} start={start} onPutAway={() => putAway(start.name!, start.card === 'done')} /></ModuleBoundary>}
          {!fresh && (!wide || !base) && <div className={styles.phoneOnly} data-move="home:balance"><Balance home={seen} showWorth={shown.includes('netWorth') && !(editing && layout.hidden.includes('netWorth'))} /></div>}
          {base && <Todo home={base} expanded={news.expanded} />}
          {editing && <EditBar layout={layout} onChange={save} onDone={() => setEditing(false)} />}
          {fresh && !start && <Welcome data-move="home:welcome" />}
        </div>
        {left.length > 0 && (
          <div className={`${styles.stack} ${styles.left}`} data-move="home:left">
            {/* 三個以上時自己分兩疊，一個放左一個放右，高度才會接近。兩個以下由樣式排。 */}
            {roomy && !editing && left.length > 2 ? [0, 1].map((side) => <div key={side} className={styles.stack}>{stack(left.filter((_, index) => index % 2 === side))}</div>) : stack(left)}
          </div>
        )}
        {right.length > 0 && <div className={`${styles.stack} ${styles.right}`} data-move="home:right">{stack(right)}</div>}
        {!fresh && !shown.length && <Card className={styles.left} data-move="home:left"><EmptyState compact title={t('ui.home.allHidden')} /></Card>}
      </div></ListMotion>
      {!fresh && (
        <footer ref={foot} className={styles.foot}>
          <Button type="button" variant="ghost" disabled={!base} onClick={() => setEditing(!editing)}><SlidersHorizontal aria-hidden="true" />{t(editing ? 'ui.home.edit.done' : 'ui.home.edit.open')}</Button>
          {home.at > 0 && <p className="type-sub">{t('ui.home.updated', { time: clock(home.at, timezone) })}</p>}
        </footer>
      )}
    </Frame>
  );
}
