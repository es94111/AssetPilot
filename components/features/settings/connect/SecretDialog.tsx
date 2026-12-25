'use client';

import { useEffect, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { useBackToAsk } from '@/components/ui/useBackToClose';
import { focusIfLost, useLast } from '../../plan/parts';
import { CopyField } from './CopyField';

export interface Secret { title: string; warning: string; label: string; value: string; focusAfter: string }

/** 只顯示一次的權杖或密鑰。真的複製到，或自己確認存好了，才關得掉。 */
export function SecretDialog({ secret, onClose, children }: { secret: Secret | null; onClose: () => void; children?: ReactNode }) {
  const shown = useLast(secret);
  return shown ? <Body key={shown.value} shown={shown} open={secret !== null} onClose={onClose}>{children}</Body> : null;
}

function Body({ shown, open, onClose, children }: { shown: Secret; open: boolean; onClose: () => void; children?: ReactNode }) {
  const { t } = useT();
  const [kept, setKept] = useState(false);
  const [failed, setFailed] = useState(false);
  // 還沒存好就關掉分頁或重新整理，內容就沒了，先問一聲。
  useEffect(() => {
    if (!open || kept) return;
    const warn = (event: BeforeUnloadEvent) => event.preventDefault();
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [open, kept]);
  const close = () => { onClose(); focusIfLost(shown.focusAfter); };
  // 還沒存好就按返回：留在原地，讓人可以自己確認已經抄下來了。
  useBackToAsk(open, () => { if (kept) close(); else setFailed(true); });
  return (
    <Dialog open={open} onOpenChange={(next) => { if (!next && kept) close(); }}>
      <DialogContent className="sm:max-w-lg" showCloseButton={false}>
        <DialogHeader>
          <DialogTitle>{shown.title}</DialogTitle>
          <DialogDescription className="text-text">{shown.warning}</DialogDescription>
        </DialogHeader>
        <CopyField label={shown.label} value={shown.value} solid={!kept} onResult={(copied) => { setFailed(!copied); if (copied) setKept(true); }} />
        {failed && (
          <label className="type-body flex min-h-12 cursor-pointer items-center gap-2.5">
            <input type="checkbox" checked={kept} onChange={(event) => setKept(event.target.checked)} className="size-5 shrink-0 accent-accent" />{t('ui.api.keptMyself')}
          </label>
        )}
        {children}
        <DialogFooter><Button type="button" variant={kept ? 'default' : 'outline'} disabled={!kept} onClick={close}>{t('ui.api.keptClose')}</Button></DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
