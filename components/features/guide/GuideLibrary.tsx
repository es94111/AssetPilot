'use client';

import {
  ArrowLeft, ArrowRight, Bell, BookOpen, CalendarDays, ChartNoAxesCombined, Check,
  ChevronRight, Circle, Database, FileDown, House, Landmark, ListChecks, Monitor,
  ReceiptText, RotateCcw, Settings2, ShieldCheck, Smartphone, Target, Users, Wallet, Wrench, X,
} from 'lucide-react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useEffect, useId, useRef, useState, useSyncExternalStore } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { Button, buttonVariants, IconButton } from '@/components/ui/button';
import { SearchField } from '@/components/ui/Field';
import lessons from '@/shared/guide/lessons.json';
import scenes from '@/shared/guide/scenes.json';
import type { Scene } from '@/lib/guide/stage';
import { GuidePlayer } from './GuidePlayer';
import styles from './library.module.css';

type Lesson = (typeof lessons)[number];

const topicIcons = {
  security: ShieldCheck,
  home: House,
  tool: Wrench,
  lunch: Wallet,
  transfer: Landmark,
  settings: Settings2,
  data: Database,
  notice: Bell,
  report: ChartNoAxesCombined,
  calendar: CalendarDays,
  invoice: ReceiptText,
  invest: ChartNoAxesCombined,
  budget: ListChecks,
  goal: Target,
  recurring: CalendarDays,
  people: Users,
  import: FileDown,
};

const progressEvent = 'assetpilot:guide-progress';
const emptyProgress = '[]';
const volatileProgress = new Map<string, string>();
const serverProgress = () => emptyProgress;

function subscribeProgress(onChange: () => void) {
  window.addEventListener('storage', onChange);
  window.addEventListener(progressEvent, onChange);
  return () => {
    window.removeEventListener('storage', onChange);
    window.removeEventListener(progressEvent, onChange);
  };
}

function readProgress(key: string) {
  if (!key) return emptyProgress;
  try {
    return volatileProgress.get(key) ?? localStorage.getItem(key) ?? emptyProgress;
  } catch {
    return volatileProgress.get(key) ?? emptyProgress;
  }
}

function parseProgress(value: string): Set<string> {
  try {
    const ids: unknown = JSON.parse(value);
    return new Set(Array.isArray(ids) ? ids.filter((id): id is string => typeof id === 'string') : []);
  } catch {
    return new Set();
  }
}

function toggleProgress(key: string, lesson: string) {
  if (!key) return;
  const done = parseProgress(readProgress(key));
  if (done.has(lesson)) done.delete(lesson);
  else done.add(lesson);
  const next = JSON.stringify([...done]);
  try {
    localStorage.setItem(key, next);
    volatileProgress.delete(key);
  } catch {
    volatileProgress.set(key, next);
  }
  window.dispatchEvent(new Event(progressEvent));
}

/** 圖、步驟、結果放在一起，標題下面第一個看到的就是示範。 */
function LessonSteps({ lesson }: { lesson: Lesson }) {
  const { t } = useT();
  return <>
    <GuidePlayer key={lesson.id} scene={(scenes as unknown as Record<string, Scene>)[lesson.id]} steps={lesson.steps} />
    <div className={styles.outcome}>
      <span className={styles.node}><Check aria-hidden /></span>
      <div><strong>{t('ui.guide.result')}</strong><p>{lesson.result}</p></div>
    </div>
  </>;
}

export interface GuideLibraryProps { onClose: () => void }

/** 課程目錄。只能看的人，先說明要記帳該去哪裡。程式不小，頁面要用 LazyGuide.tsx 裡的，不要直接匯入這一支。 */
export function GuideLibrary({ onClose }: GuideLibraryProps) {
  const { t } = useT();
  const { readOnly } = useActiveLedger();
  const { user, error: userError } = useCurrentUser();
  const pathname = usePathname();
  const userKey = user ? `assetpilot:guide:completed:v1:${user.id}` : '';
  const savedProgress = useSyncExternalStore(subscribeProgress, () => readProgress(userKey), serverProgress);
  const completed = parseProgress(savedProgress);
  const progressUnavailable = Boolean(userError || volatileProgress.has(userKey));
  const [query, setQuery] = useState('');
  const [group, setGroup] = useState('');
  const [selected, setSelected] = useState<string>();
  /** 按的是上一課。 */
  const [back, setBack] = useState(false);
  const library = useRef<HTMLElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const origin = useRef('');
  const titleId = useId();
  const topicsId = useId();

  const available = lessons.filter(lesson => !lesson.admin || user?.isAdmin);
  const groups = [...new Set(available.map(lesson => lesson.group))];
  const activeGroup = group && groups.includes(group) ? group : '';
  const terms = query.toLowerCase().trim().split(/\s+/u).filter(Boolean);
  const visible = available.filter(lesson => {
    if (activeGroup && activeGroup !== lesson.group) return false;
    const searchText = [lesson.id, lesson.title, lesson.group, lesson.web, lesson.app, ...lesson.steps, lesson.result].join(' ').toLowerCase();
    return terms.every(term => searchText.includes(term));
  });
  const index = available.findIndex(lesson => lesson.id === selected);
  const lesson = available[index];
  const doneCount = available.filter(item => completed.has(item.id)).length;

  useEffect(() => {
    if (!selected && origin.current) {
      const row = document.getElementById(origin.current);
      origin.current = '';
      if (row) {
        row.focus();
        return;
      }
    }
    // 先對齊教學開頭，避免新課的示範在畫面下方播完。
    title.current?.focus({ preventScroll: true });
    library.current?.scrollIntoView({ block: 'start', behavior: 'instant' });
  }, [selected]);

  function openLesson(id: string, back = false) {
    setBack(back);
    setSelected(id);
  }

  const path = lesson?.path;
  const feature = path?.startsWith('/') && !path.startsWith('//') && !path.startsWith('/login') && !/[?&]action=/i.test(path)
    ? path
    : undefined;

  return (
    <section ref={library} aria-labelledby={titleId} className={styles.library}>
      <header className={styles.toolbar}>
        {lesson ? <Button type="button" variant="ghost" onClick={() => setSelected(undefined)}><ArrowLeft aria-hidden />{t('ui.guide.topics')}</Button> : <span />}
        <IconButton label={t('common.close')} onClick={onClose} icon={<X aria-hidden />} />
      </header>
      {lesson ? (
        <article className={styles.article} data-back={back || undefined} key={lesson.id}>
          <header className={styles.lessonHeader}>
            <h2 id={titleId} className="type-title" ref={title} tabIndex={-1}>{lesson.title}</h2>
            <span className="type-sub text-text2">{lesson.group}</span>
          </header>
          <LessonSteps lesson={lesson} />
          <dl className={styles.platforms}>
            <div><dt><Monitor aria-hidden />{t('ui.guide.web')}</dt><dd>{lesson.web}</dd></div>
            <div><dt><Smartphone aria-hidden />{t('ui.guide.app')}</dt><dd>{lesson.app}</dd></div>
          </dl>
          <div className={styles.actions}>
            {feature && <Link className={buttonVariants({ variant: 'outline' })} href={feature} onClick={event => {
              // 同一頁沒有路徑變更事件，直接回到該頁。換頁時讓外層依路徑關閉教學。
              if (pathname === feature && !event.metaKey && !event.ctrlKey && !event.shiftKey && !event.altKey) {
                event.preventDefault();
                onClose();
              }
            }}>{t('ui.guide.go')}<ArrowRight aria-hidden /></Link>}
            <Button
              type="button" variant={completed.has(lesson.id) ? 'secondary' : 'default'}
              disabled={!userKey}
              onClick={() => toggleProgress(userKey, lesson.id)}
            >
              {completed.has(lesson.id) ? <RotateCcw aria-hidden /> : <Check aria-hidden />}
              {t(completed.has(lesson.id) ? 'ui.guide.reset' : 'ui.guide.complete')}
            </Button>
          </div>
          <p className={styles.lessonStatus} role="status">
            {completed.has(lesson.id) && <><Check aria-hidden />{t('ui.guide.completed')}</>}
          </p>
          {progressUnavailable && <p className="type-sub text-text2" role="status">{t('ui.guide.progressUnavailable')}</p>}
          <nav className={styles.chapterNav} aria-label={t('ui.guide.topics')}>
            {[available[index - 1], available[index + 1]].map((item, direction) => item ? (
              <button type="button" key={item.id} className={styles.chapterButton} onClick={() => openLesson(item.id, direction === 0)}>
                {direction === 0 ? <ArrowLeft aria-hidden /> : <ArrowRight aria-hidden />}
                <span><small>{t(direction === 0 ? 'ui.guide.prevLesson' : 'ui.guide.nextLesson')}</small>{item.title}</span>
              </button>
            ) : <span key={direction} />)}
          </nav>
        </article>
      ) : (
        <div className={styles.catalog}>
          <div className={styles.catalogHeader}>
            <div>
              <h2 id={titleId} className="type-title" ref={title} tabIndex={-1}>{t('ui.guide.topics')}</h2>
              <p className="type-body text-text2">{t(readOnly ? 'ui.ledgers.welcome.viewer' : 'ui.guide.pick')}</p>
            </div>
            <div className={styles.progress}>
              <label htmlFor={`${titleId}-progress`}>
                {t('ui.guide.progress')} <strong>{doneCount} / {available.length}</strong>
              </label>
              <progress id={`${titleId}-progress`} value={doneCount} max={available.length} />
              <small>{t(progressUnavailable ? 'ui.guide.progressUnavailable' : 'ui.guide.local')}</small>
            </div>
          </div>
          <div className={styles.filters}>
            <SearchField label={t('ui.guide.search')} value={query} onChange={setQuery} />
            <div className={styles.groupField}>
              <label className="type-sub text-text2" htmlFor={topicsId}>{t('ui.guide.topics')}</label>
              <select id={topicsId} value={activeGroup} onChange={event => setGroup(event.target.value)}>
                <option value="">{t('ui.guide.all')}</option>
                {groups.map(name => <option value={name} key={name}>{name}</option>)}
              </select>
            </div>
          </div>
          {!visible.length ? (
            <div className={styles.empty} role="status">
              <p>{t('ui.guide.empty')}</p>
              <Button type="button" variant="outline" onClick={() => { setQuery(''); setGroup(''); title.current?.focus(); }}>
                {t('ui.guide.clearSearch')}
              </Button>
            </div>
          ) : groups.map(name => {
            const items = visible.filter(item => item.group === name);
            if (!items.length) return null;
            const first = items[0];
            const GroupIcon = topicIcons[first.scene as keyof typeof topicIcons] ?? BookOpen;
            return (
              <section className={styles.group} key={name}>
                <h3><GroupIcon aria-hidden />{name}</h3>
                <ul role="list">
                  {items.map(item => {
                    const id = `${titleId}-${item.id}`;
                    const done = completed.has(item.id);
                    return (
                      <li key={item.id}>
                        <button type="button" id={id} className={styles.lessonRow} onClick={() => {
                          origin.current = id;
                          openLesson(item.id);
                        }}>
                          {done ? <Check className={styles.done} aria-hidden /> : <Circle className={styles.pending} aria-hidden />}
                          <span>{item.title}{done && <span className="sr-only"> · {t('ui.guide.completed')}</span>}</span>
                          <ChevronRight className={styles.chevron} aria-hidden />
                        </button>
                      </li>
                    );
                  })}
                </ul>
              </section>
            );
          })}
        </div>
      )}
    </section>
  );
}
