'use client';

import { useEffect, useRef, useState, type ComponentType } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useShell } from '@/components/layout/ShellContext';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogTitle } from '@/components/ui/dialog';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { useBackToClose } from '@/components/ui/useBackToClose';
import type { GuideProps } from './Guide';
import styles from './guide.module.css';
// 樣式不能跟著延後載入，原因見 LazyTransactionForm.tsx。
import './library.module.css';
import './player.module.css';
import './stage.module.css';

type Guide = ComponentType<GuideProps>;

/** 載入過就留著，關掉再開不必重來。 */
let loaded: Guide | null = null;
const load = () => import('./Guide').then((module) => (loaded = module.Guide));

/**
 * 教學有六十課的課文和動畫，不放進每一頁都要下載的那一份。頁面閒下來先載好，斷線時也打得開；
 * 還沒載好就要用（wanted），馬上去載，載不到時呼叫 onFail。
 */
function useGuide(wanted: boolean, onFail: () => void) {
  const [Guide, setGuide] = useState(() => loaded);
  const fail = useRef(onFail);
  useEffect(() => { fail.current = onFail; });

  useEffect(() => {
    if (Guide) return;
    let gone = false;
    const get = () => load().then(
      (guide) => { if (!gone) setGuide(() => guide); },
      () => { if (!gone && wanted) fail.current(); }, // 連不上網路，或網站剛更新過
    );
    if (wanted) {
      void get();
      return () => { gone = true; };
    }
    const idle = window.requestIdleCallback?.(() => void get(), { timeout: 10_000 });
    const timer = idle === undefined ? window.setTimeout(() => void get(), 3000) : 0; // Safari 沒有 requestIdleCallback
    return () => {
      gone = true;
      if (idle !== undefined) window.cancelIdleCallback(idle);
      window.clearTimeout(timer);
    };
  }, [Guide, wanted]);

  return Guide;
}

/** 還在下載的樣子，大小和入門的第一步相近，載好時不會跳。 */
function Waiting({ onClose }: { onClose: () => void }) {
  const { t } = useT();
  return (
    <div className={styles.guide}>
      <div className={styles.tools}>
        <Skeleton className="h-6 w-24" />
        <Button type="button" variant="ghost" onClick={onClose}>{t('ui.guide.skip')}</Button>
      </div>
      <Loading className={styles.spread}>
        <Skeleton className="h-72 rounded-card" />
        <div className={styles.copy}>
          <Skeleton className="h-4 w-28" />
          <Skeleton className="mt-4 h-7 w-3/4" />
          <Skeleton className="mt-3 h-12" />
          <Skeleton className="mt-6 h-11" />
        </div>
      </Loading>
    </div>
  );
}

/** 首頁的卡片裡直接放教學。載不到時由 onFail 換成別的內容。 */
export function InlineGuide({ onFail, ...props }: GuideProps & { onFail: () => void }) {
  const Guide = useGuide(true, onFail);
  return Guide ? <Guide {...props} /> : <Waiting onClose={props.onClose} />;
}

/** 從帳號選單或「更多」重看，不必先離開原本的頁面。 */
export function GuideDialog() {
  const { panel, setPanel, quickAdd } = useShell();
  const { t } = useT();
  const show = useToast();
  const popup = useRef<HTMLDivElement>(null);
  const open = panel === 'guide';
  const close = () => setPanel(null);
  // 載不到時只關掉這個視窗，頁面和正在做的事都留著。
  const Guide = useGuide(open, () => { close(); show(t('ui.guide.notReady'), 'error'); });
  useBackToClose(open, close);
  return (
    <Dialog open={open} onOpenChange={(next) => { if (!next) close(); }}>
      {/* 還在下載時焦點停在視窗上，內容換成教學時才不會跟著骨架一起消失。 */}
      <DialogContent ref={popup} initialFocus={Guide ? undefined : popup} className="gap-0 p-0 sm:max-w-[53rem]" showCloseButton={false}>
        <DialogTitle className="sr-only">{t('ui.guide.title')}</DialogTitle>
        {Guide ? <Guide onClose={close} onAdd={() => quickAdd()} /> : <Waiting onClose={close} />}
      </DialogContent>
    </Dialog>
  );
}
