'use client';

import {
  ArrowLeft, ArrowRight, Bell, BookOpen, CalendarDays, ChartNoAxesCombined, Check,
  ChevronRight, Circle, Database, FileDown, House, Landmark, ListChecks, Monitor,
  ReceiptText, RotateCcw, Settings2, ShieldCheck, Smartphone, Target, Users, Wallet, Wrench, X,
} from 'lucide-react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useEffect, useId, useRef, useState, useSyncExternalStore } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { Button, buttonVariants, IconButton } from '@/components/ui/button';
import { SearchField } from '@/components/ui/Field';
import lessons from '@/shared/guide/lessons.json';
import { GuideScene } from './GuideScene';
import styles from './library.module.css';

type Lesson = (typeof lessons)[number];

const scenes = {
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

function isIllustrated(id: string): id is import('./GuideScene').Scene {
  return id === 'lunch' || id === 'budget' || id === 'report' || id === 'transfer' || id === 'recurring' || id === 'invest' || id === 'import';
}

function LessonSteps({ lesson, replay }: { lesson: Lesson; replay: number }) {
  const { t } = useT();
  const Icon = scenes[lesson.scene as keyof typeof scenes];
  const scene = isIllustrated(lesson.id) ? lesson.id : null;
  return (
    <div className={styles.demo} data-scene={lesson.scene} data-illustrated={scene ? true : undefined}>
      {scene && <GuideScene lesson={scene} replay={replay + 1} />}
      <div className={styles.demoBody}>
        <h3 className={styles.demoHeading}><Icon aria-hidden />{t('ui.guide.steps')}</h3>
        <div className={styles.sequence} data-illustrated={scene ? true : undefined} key={replay}>
          <ol className={styles.steps} role="list">
            {lesson.steps.map((step, index) => (
              <li className={styles.step} key={step}>
                <span className={styles.node} aria-hidden>{index + 1}</span>
                <span>{step}</span>
              </li>
            ))}
          </ol>
          <div className={styles.outcome}>
            <span className={styles.node}><Check aria-hidden /></span>
            <div><strong>{t('ui.guide.result')}</strong><p>{lesson.result}</p></div>
          </div>
        </div>
      </div>
    </div>
  );
}

export function GuideLibrary({ onBack, onClose }: { onBack: () => void; onClose: () => void }) {
  const { t } = useT();
  const { user, error: userError } = useCurrentUser();
  const pathname = usePathname();
  const userKey = user ? `assetpilot:guide:completed:v1:${user.id}` : '';
  const savedProgress = useSyncExternalStore(subscribeProgress, () => readProgress(userKey), serverProgress);
  const completed = parseProgress(savedProgress);
  const progressUnavailable = Boolean(userError || volatileProgress.has(userKey));
  const [query, setQuery] = useState('');
  const [group, setGroup] = useState('');
  const [selected, setSelected] = useState<string>();
  const [replay, setReplay] = useState(0);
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
    // 首頁上方有總覽。先對齊教學開頭，避免新課的示範在畫面下方播完。
    title.current?.focus({ preventScroll: true });
    library.current?.scrollIntoView({ block: 'start', behavior: 'instant' });
  }, [selected]);

  function openLesson(id: string) {
    setReplay(0);
    setSelected(id);
  }

  const path = lesson?.path;
  const feature = path?.startsWith('/') && !path.startsWith('//') && !path.startsWith('/login') && !/[?&]action=/i.test(path)
    ? path
    : undefined;

  return (
    <section ref={library} aria-labelledby={titleId} className={styles.library}>
      <header className={styles.toolbar}>
        <Button type="button" variant="ghost" onClick={lesson ? () => setSelected(undefined) : onBack}>
          <ArrowLeft aria-hidden />
          {t(lesson ? 'ui.guide.topics' : 'ui.guide.back')}
        </Button>
        <IconButton label={t('common.close')} onClick={onClose} icon={<X aria-hidden />} />
      </header>
      {lesson ? (
        <article className={styles.article} key={lesson.id}>
          <header className={styles.lessonHeader}>
            <h2 id={titleId} className="type-title" ref={title} tabIndex={-1}>{lesson.title}</h2>
            <span className="type-sub text-text2">{lesson.group}</span>
          </header>
          <dl className={styles.platforms}>
            <div><dt><Monitor aria-hidden />{t('ui.guide.web')}</dt><dd>{lesson.web}</dd></div>
            <div><dt><Smartphone aria-hidden />{t('ui.guide.app')}</dt><dd>{lesson.app}</dd></div>
          </dl>
          <LessonSteps lesson={lesson} replay={replay} />
          <div className={styles.actions}>
            <Button type="button" variant="ghost" onClick={() => setReplay(value => value + 1)}>
              <RotateCcw aria-hidden />{t('ui.guide.replay')}
            </Button>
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
              <button type="button" key={item.id} className={styles.chapterButton} onClick={() => openLesson(item.id)}>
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
              <p className="type-body text-text2">{t('ui.guide.pick')}</p>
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
            const GroupIcon = scenes[first.scene as keyof typeof scenes] ?? BookOpen;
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
