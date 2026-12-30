'use client';

import { BookOpen, Check, ChevronLeft, ChevronRight, Play, Plus, RotateCcw } from 'lucide-react';
import Link from 'next/link';
import { useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { Button, buttonVariants } from '@/components/ui/button';
import { GuideLibrary } from './GuideLibrary';
import { GuideScene } from './GuideScene';
import styles from './guide.module.css';

const steps = [
  ['lunch', 'ui.app.start.add.title', 'ui.app.start.add.body'],
  ['budget', 'ui.app.start.home.title', 'ui.app.start.home.body'],
  ['report', 'ui.app.start.more.title', 'ui.app.start.more.body'],
] as const;

export type GuideProps = { onClose: () => void; onAdd: () => void; first?: boolean };

/** 三步入門，可以再進到完整的課程目錄。只能看的人直接看目錄，不教他記帳。程式不小，頁面要用 LazyGuide.tsx 裡的，不要直接匯入這一支。 */
export function Guide({ onClose, onAdd, first }: GuideProps) {
  const { t } = useT();
  const { canWrite, readOnly } = useActiveLedger();
  const [index, setIndex] = useState(0);
  const [library, setLibrary] = useState(false);
  const [practice, setPractice] = useState(0);
  const [replay, setReplay] = useState(0);
  const more = useRef<HTMLButtonElement>(null);
  const [lesson, title, body] = steps[index];
  const initial = index === 0, last = index === steps.length - 1;
  const go = (next: number) => {
    setReplay(0);
    setIndex(next);
  };
  return (
    <section aria-label={t('ui.guide.title')} className={styles.guide}>
      {library || readOnly ? <GuideLibrary onBack={readOnly ? undefined : () => {
        setLibrary(false);
        requestAnimationFrame(() => more.current?.focus());
      }} onClose={onClose} /> : <>
        <div className={styles.tools}>
          <button ref={more} type="button" className={buttonVariants({ variant: 'ghost' })} onClick={() => setLibrary(true)}>
            <BookOpen aria-hidden />{t('ui.guide.more')}
          </button>
          <Button type="button" variant="ghost" onClick={onClose}>{t('ui.guide.skip')}</Button>
        </div>
        <div className={styles.spread}>
          <div className={styles.demo}>
            <GuideScene lesson={lesson} replay={initial ? practice : replay} />
            <p className="type-sub text-text2">{t('ui.guide.example')}</p>
            <div className={styles.try}>
              <Button variant="secondary" type="button" onClick={() => initial ? setPractice(n => n + 1) : setReplay(n => n + 1)}>
                {initial && !practice ? <Play aria-hidden /> : <RotateCcw aria-hidden />}
                {t(initial && !practice ? 'ui.guide.practice' : 'ui.guide.replay')}
              </Button>
              <span role="status" className={styles.status}>
                {initial && practice > 0 && <><Check size={16} aria-hidden />{t('ui.guide.done')}</>}
              </span>
            </div>
          </div>
          <div className={styles.copy}>
            <div aria-live="polite" aria-atomic="true">
              <div className={styles.progress}>
                <span className={styles.steps} aria-hidden>{steps.map(([id], i) => <i key={id} data-current={index === i || undefined} />)}</span>
                {t('ui.entry.steps', { step: index + 1, total: steps.length })}
              </div>
              <div className={styles.words} key={lesson}>
                <h2 className="type-title">{t(title)}</h2>
                <p className="type-body mt-2 text-pretty text-text2">{t(body)}</p>
              </div>
            </div>
            <div className={styles.actions}>
              {!initial && <Button type="button" variant="ghost" onClick={() => go(index - 1)}>
                <ChevronLeft aria-hidden />{t('ui.guide.previous')}
              </Button>}
              <Button type="button" onClick={last ? onClose : () => go(index + 1)}>
                {t(last ? 'ui.app.start.look' : 'ui.guide.next')}{!last && <ChevronRight aria-hidden />}
              </Button>
            </div>
            {canWrite && <div className={styles.start}>
              {first && <p className="type-sub w-full text-text2">{t('ui.home.welcome.title')}</p>}
              <Button type="button" variant="outline" onClick={onAdd}><Plus aria-hidden />{t('ui.shell.add')}</Button>
              {first && <Link className={buttonVariants({ variant: 'ghost', size: 'sm' })} href="/settings/export">{t('ui.home.welcome.import')}</Link>}
            </div>}
          </div>
        </div>
      </>}
    </section>
  );
}
