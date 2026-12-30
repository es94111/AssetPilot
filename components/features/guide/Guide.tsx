'use client';

import { BookOpen, Check, ChevronLeft, ChevronRight, Play, Plus, RotateCcw } from 'lucide-react';
import Link from 'next/link';
import { useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useShell } from '@/components/layout/ShellContext';
import { Button, buttonVariants } from '@/components/ui/button';
import { Dialog, DialogContent, DialogTitle } from '@/components/ui/dialog';
import { useBackToClose } from '@/components/ui/useBackToClose';
import { GuideLibrary } from './GuideLibrary';
import { GuideScene } from './GuideScene';
import styles from './guide.module.css';

const steps = [
  ['lunch', 'ui.app.start.add.title', 'ui.app.start.add.body'],
  ['budget', 'ui.app.start.home.title', 'ui.app.start.home.body'],
  ['report', 'ui.app.start.more.title', 'ui.app.start.more.body'],
] as const;

type Props = { onClose: () => void; onAdd: () => void; first?: boolean };

export function Guide({ onClose, onAdd, first }: Props) {
  const { t } = useT();
  const { canWrite } = useActiveLedger();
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
      {library ? <GuideLibrary onBack={() => {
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

/** 從帳號選單或「更多」重看，不必先離開原本的頁面。 */
export function GuideDialog() {
  const { panel, setPanel, quickAdd } = useShell();
  const { t } = useT();
  const open = panel === 'guide';
  const close = () => setPanel(null);
  useBackToClose(open, close);
  return (
    <Dialog open={open} onOpenChange={next => { if (!next) close(); }}>
      <DialogContent className="gap-0 p-0 sm:max-w-[53rem]" showCloseButton={false}>
        <DialogTitle className="sr-only">{t('ui.guide.title')}</DialogTitle>
        <Guide onClose={close} onAdd={() => quickAdd()} />
      </DialogContent>
    </Dialog>
  );
}
