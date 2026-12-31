'use client';

import { BookOpen, Check, ChevronDown, X } from 'lucide-react';
import Link from 'next/link';
import { useId, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { focusIfLost } from '@/components/features/plan/parts';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { useShell } from '@/components/layout/ShellContext';
import { Button, buttonVariants, IconButton } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Collapse } from '@/components/ui/Collapse';
import { fadeOut } from '@/lib/motion';
import type { HomeData, HomeStart, StartStep } from '@/types/api';
import { useSay } from '../format';
import { doneBefore, doneCount, justDone, restingFilm, STEPS, type Film, type Seen } from './model';
import styles from './start.module.css';
import { StartArt } from './StartArt';
import { BalanceStep, BudgetStep, RecurringStep } from './steps';

/** 換頁回來時還記得，才知道剛做完哪一件。重新整理就沒有了。 */
let seen: Seen | null = null;
/** 這次打開網頁已經演過的卡片。空帳本的首頁會看好幾次，不必每次都演。 */
const played = new Set<string>();

interface Showing { film: Film; done: number; still: boolean; /** 演之前的總資產。 */ worth: number }

/** 現在要演哪一段。start 是伺服器給的，內容相同時不重來。 */
function useFilm(home: HomeData, start: HomeStart): Showing | null {
  const owner = useCurrentUser().user?.id ?? '';
  const [showing, setShowing] = useState<Showing | null>(null);
  const version = JSON.stringify([owner, start.card, start.steps]);
  useLayoutEffect(() => {
    if (!owner) return;
    const just = justDone(seen, owner, start), film = just && start.card === 'list' ? just : restingFilm(start);
    const once = `${owner}:${film}`, first = film !== 'recorded' && start.card !== 'list' && !played.has(once);
    setShowing({ film, done: doneBefore(film, start.steps), still: !(just || first), worth: seen?.worth ?? home.netWorth.total });
    played.add(once);
    seen = { owner, start, worth: home.netWorth.total };
  }, [version]); // eslint-disable-line react-hooks/exhaustive-deps -- 金額之後變動時不重演
  return showing;
}

/** 小圖裡的字都是使用者自己的，不是示範。 */
function useValues(home: HomeData, start: HomeStart, showing: Showing | null): Record<string, string> {
  const { t } = useT();
  const say = useSay();
  if (!showing) return {};
  const { film, still, worth } = showing, [first] = home.recent;
  switch (film) {
    case 'recorded': return still || !first ? { name: t('ui.start.next'), amount: '' } : {
      name: first.note || first.categoryName || t('ui.start.record'), amount: say(first.type === 'expense' ? -first.amount : first.amount),
    };
    case 'budget': return { was: say(home.net), now: say(home.budget?.left ?? 0) };
    case 'balance': return { was: say(worth), now: say(home.netWorth.total) };
    case 'back': return { then: lastDay(t, start.lastDate!, home.today) };
    default: return {};
  }
}

const lastDay = (t: (key: string, vars?: Record<string, string | number>) => string, date: string, today: string) => {
  const [year, month, day] = date.split('-').map(Number);
  return t(date.slice(0, 4) === today.slice(0, 4) ? 'ui.start.day' : 'ui.start.dayOfYear', { year, month, day });
};

/**
 * 首頁最上面的引導卡，一次只有一張，放在頁面裡，不跳視窗。做完沒有由帳本的資料決定，所以中斷了可以接著做，換手機也一樣。
 * 要放哪一張由伺服器決定，規則在 server/internal/dashboard/start.go。
 */
export function StartCard({ home, start, onPutAway }: { home: HomeData; start: HomeStart; /** 已經淡出，可以拿掉了。 */ onPutAway: () => void }) {
  const { t } = useT();
  const { quickAdd, setPanel } = useShell();
  const id = useId();
  const box = useRef<HTMLDivElement>(null);
  const showing = useFilm(home, start), values = useValues(home, start, showing);
  const leave = async () => {
    await fadeOut(box.current?.closest('section'));
    onPutAway();
    focusIfLost('main-content');
  };
  const heading = (title: ReactNode, body?: ReactNode) => (
    <div className="min-w-0 flex-1 [overflow-wrap:anywhere]">
      <h2 id={id} tabIndex={-1} className="type-section text-pretty outline-none">{title}</h2>
      {body && <p className="type-body mt-0.5 max-w-[40rem] text-pretty text-text2">{body}</p>}
    </div>
  );
  const importing = (label: string) => <Link href="/settings/export" className={buttonVariants({ variant: 'outline' })}>{label}</Link>;
  const cards: Record<HomeStart['card'], () => ReactNode> = {
    start: () => (
      <>
        {heading(t('ui.home.welcome.title'), t('ui.start.body'))}
        <div className={styles.actions}>
          <Button type="button" onClick={() => quickAdd()}>{t('ui.home.welcome.add')}</Button>
          {importing(t('ui.home.welcome.import'))}
          <Button type="button" variant="ghost" className={styles.last} onClick={() => setPanel('guide')}><BookOpen aria-hidden />{t('ui.guide.title')}</Button>
        </div>
      </>
    ),
    list: () => <List home={home} steps={start.steps!} titleId={id} heading={heading} onPutAway={leave} />,
    done: () => (
      <>
        {heading(t('ui.start.allDone'), t('ui.start.allDoneHint'))}
        <div className={styles.actions}><Button type="button" variant="secondary" onClick={leave}>{t('ui.start.ok')}</Button></div>
      </>
    ),
    back: () => (
      <>
        <div className="flex items-start gap-2">
          {heading(t('ui.start.back', { date: lastDay(t, start.lastDate!, home.today) }), t('ui.start.backBody'))}
          <IconButton label={t('common.close')} icon={<X />} className="-me-2 -mt-1.5" onClick={leave} />
        </div>
        <div className={styles.actions}>
          <Button type="button" onClick={() => quickAdd()}>{t('ui.start.today')}</Button>
          {importing(t('ui.start.missed'))}
          <Link href={`/dashboard?month=${start.lastDate!.slice(0, 7)}`} className={buttonVariants({ variant: 'ghost', className: styles.last })}>{t('ui.start.last')}</Link>
        </div>
      </>
    ),
  };
  return (
    <Card padded={false} aria-labelledby={id} data-home-start={start.card} data-move="home:start">
      <div ref={box} className={styles.card}>
        <div className={styles.layout}>
          {showing ? <StartArt film={showing.film} done={showing.done} still={showing.still} values={values} /> : <div className={styles.art} />}
          <div className={styles.body}>{cards[start.card]()}</div>
        </div>
      </div>
    </Card>
  );
}

/** 四件事的清單。一次打開一件，存好就換下一件。 */
function List({ home, steps, titleId, heading, onPutAway }: {
  home: HomeData; steps: Record<StartStep, boolean>; titleId: string; heading: (title: ReactNode, body?: ReactNode) => ReactNode; onPutAway: () => void;
}) {
  const { t } = useT();
  const say = useSay();
  const id = useId();
  /** 存好了，首頁還在重新讀取的那幾件。 */
  const [saved, setSaved] = useState<Partial<Record<StartStep, boolean>>>({});
  const isDone = (step: StartStep, also = saved) => steps[step] || also[step] === true;
  /** 使用者自己打開或收起的。沒有動過就打開下一件。 */
  const [picked, setPicked] = useState<StartStep | 'none' | null>(null);
  const next = STEPS.find((step) => !isDone(step)), open = picked && (picked === 'none' || !isDone(picked)) ? picked : next;
  const finish = (step: StartStep) => {
    const now = { ...saved, [step]: true };
    setSaved(now);
    setPicked(null);
    const after = STEPS.find((other) => !isDone(other, now));
    focusIfLost(after ? `${id}-${after}` : titleId);
  };
  const left = STEPS.filter((step) => !isDone(step)).length;
  const month = Number(home.yearMonth.slice(5));
  const results: Record<StartStep, string> = {
    budget: home.budget ? t('ui.start.budgetDone', { month, amount: say(home.budget.left) }) : '',
    balance: steps.balance ? t('ui.start.balanceDone', { amount: say(home.netWorth.total) }) : '',
    recurring: '',
  };
  const contents: Record<StartStep, () => ReactNode> = {
    budget: () => <BudgetStep home={home} onDone={() => finish('budget')} />,
    balance: () => <BalanceStep onDone={() => finish('balance')} />,
    recurring: () => <RecurringStep />,
  };
  return (
    <>
      <div className="flex items-start justify-between gap-2">
        {heading(t('ui.start.title'), doneCount(steps) === 1 && left === 3 ? t('ui.start.why') : left > 0 && t('ui.start.left', { count: left }))}
        <Button type="button" variant="ghost" size="sm" className="-me-2 -mt-1.5 shrink-0" onClick={onPutAway}>{t('ui.start.hide')}</Button>
      </div>
      <ul className="mt-2 divide-y divide-line">
        <Done title={t('ui.start.record')} />
        {STEPS.map((step) => isDone(step) ? <Done key={step} title={t(`ui.start.${step}`)} result={results[step]} /> : (
          <li key={step}>
            <h3>
              <button
                type="button" id={`${id}-${step}`} aria-expanded={open === step} aria-controls={`${id}-${step}-panel`} className={styles.step}
                onClick={() => setPicked(open === step ? 'none' : step)}
              >
                <span aria-hidden="true" className={styles.todo} />
                <span className="type-row min-w-0 flex-1">{t(`ui.start.${step}`)}</span>
                <ChevronDown aria-hidden="true" className={styles.arrow} />
              </button>
            </h3>
            <div id={`${id}-${step}-panel`}><Collapse open={open === step} className="ps-9">{contents[step]()}</Collapse></div>
          </li>
        ))}
      </ul>
    </>
  );
}

function Done({ title, result }: { title: string; result?: string }) {
  const { t } = useT();
  return (
    <li className={styles.step} data-done="">
      <span className={styles.tick}><Check aria-hidden="true" strokeWidth={3} /><span className="sr-only">{t('ui.start.finished')}</span></span>
      <span className="min-w-0 flex-1 [overflow-wrap:anywhere]"><span className="type-row block text-text2">{title}</span>{result && <span className="type-sub block text-text2">{result}</span>}</span>
    </li>
  );
}
