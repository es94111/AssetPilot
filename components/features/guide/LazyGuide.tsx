'use client';

import { X } from 'lucide-react';
import { useEffect, useRef, useState, type ComponentType } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useShell } from '@/components/layout/ShellContext';
import { IconButton } from '@/components/ui/button';
import { Dialog, DialogContent, DialogTitle } from '@/components/ui/dialog';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { useBackToClose } from '@/components/ui/useBackToClose';
import type { GuideLibraryProps } from './GuideLibrary';
// 樣式不能跟著延後載入，原因見 LazyTransactionForm.tsx。
import styles from './library.module.css';
import './player.module.css';
import './stage.module.css';

type Library = ComponentType<GuideLibraryProps>;

/** 載入過就留著，關掉再開不必重來。 */
let loaded: Library | null = null;
const load = () => import('./GuideLibrary').then((module) => (loaded = module.GuideLibrary));

/**
 * 教學有六十課的課文和動畫，不放進每一頁都要下載的那一份。頁面閒下來先載好，斷線時也打得開；
 * 還沒載好就要用（wanted），馬上去載，載不到時呼叫 onFail。
 */
function useLibrary(wanted: boolean, onFail: () => void) {
  const [Library, setLibrary] = useState(() => loaded);
  const fail = useRef(onFail);
  useEffect(() => { fail.current = onFail; });

  useEffect(() => {
    if (Library) return;
    let gone = false;
    const get = () => load().then(
      (library) => { if (!gone) setLibrary(() => library); },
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
  }, [Library, wanted]);

  return Library;
}

/** 還在下載的樣子，和目錄相近，載好時不會跳。 */
function Waiting({ onClose }: { onClose: () => void }) {
  const { t } = useT();
  return (
    <div className={styles.library}>
      <div className={styles.toolbar}><span /><IconButton label={t('common.close')} onClick={onClose} icon={<X aria-hidden />} /></div>
      <Loading className={styles.catalog}>
        <Skeleton className="h-7 w-32" />
        <Skeleton className="h-12" />
        <Skeleton className="h-72" />
      </Loading>
    </div>
  );
}

/** 使用教學的課程目錄。從帳號選單、「更多」或首頁的引導卡打開，不必先離開原本的頁面。 */
export function GuideDialog() {
  const { panel, setPanel } = useShell();
  const { t } = useT();
  const show = useToast();
  const popup = useRef<HTMLDivElement>(null);
  const open = panel === 'guide';
  // 目錄一出現就把焦點移到標題，對話框來不及記住原本在哪裡，所以自己記。
  const origin = useRef<HTMLElement | null>(null), [wasOpen, setWasOpen] = useState(false);
  if (open !== wasOpen) {
    setWasOpen(open);
    if (open) origin.current = document.activeElement as HTMLElement | null;
  }
  const close = () => setPanel(null);
  // 載不到時只關掉這個視窗，頁面和正在做的事都留著。
  const Library = useLibrary(open, () => { close(); show(t('ui.guide.notReady'), 'error'); });
  useBackToClose(open, close);
  return (
    <Dialog open={open} onOpenChange={(next) => { if (!next) close(); }}>
      {/* 還在下載時焦點停在視窗上，內容換成教學時才不會跟著骨架一起消失。 */}
      <DialogContent ref={popup} initialFocus={Library ? undefined : popup} finalFocus={() => (origin.current?.isConnected && origin.current !== document.body ? origin.current : true)} className="gap-0 p-0 sm:max-w-[53rem]" showCloseButton={false}>
        <DialogTitle className="sr-only">{t('ui.guide.title')}</DialogTitle>
        {Library ? <Library onClose={close} /> : <Waiting onClose={close} />}
      </DialogContent>
    </Dialog>
  );
}
