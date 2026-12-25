'use client';

import { Copy, Download } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { useBackToAsk } from '@/components/ui/useBackToClose';
import { badReply } from '@/lib/clientApi';
import { withStepUp } from '@/lib/reauthClient';
import { focusIfLost, Notice, useLast } from '../../plan/parts';
import { StepUpError } from '../Reauth';
import { useAct } from '../shared/act';
import type { Confirmation } from '../shared/Confirm';
import { Group, Setting } from '../shared/list';
import { useWhen } from '../shared/when';
import { FEW_CODES, type CodeStatus } from './safety';

const URL_CODES = '/api/account/recovery-codes';

/** 產生復原碼。第一次直接做，換一批以前先說舊的會失效。摘要和這一區的按鈕共用同一個。 */
export function useRecoveryCodes(status: CodeStatus | null, onChange: () => void, onConfirm: (item: Confirmation) => void) {
  const { t } = useT();
  const tc = (key: string, vars?: Record<string, number>) => t(`ui.settings.codes.${key}`, vars);
  const { busy, error, run, clear } = useAct(onChange);
  const [codes, setCodes] = useState<string[] | null>(null);
  const request = async () => {
    const reply: { codes?: string[] } = await withStepUp((proof) => fetch(URL_CODES, {
      method: 'POST', credentials: 'include', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(proof),
    }));
    if (!Array.isArray(reply.codes) || !reply.codes.length) throw badReply();
    setCodes(reply.codes);
    onChange();
  };
  const make = () => {
    clear();
    if (!status?.generated || status.remaining === 0) return void run(request, tc('unsure'));
    onConfirm({
      title: tc('againTitle'), action: tc('again'), danger: true, effects: [tc('againOld', { count: status.remaining }), tc('againNew')],
      run: request, unsure: tc('unsure'), onUnsure: onChange,
    });
  };
  return { make, busy, error, codes, forget: () => { setCodes(null); focusIfLost('recovery-codes'); } };
}

/** 復原碼的狀態與產生。明文只在產生時看得到一次，由 CodesDialog 顯示。 */
export function RecoveryCodes({ status, failed, flow, onRetry }: { status: CodeStatus | null; failed: boolean; flow: ReturnType<typeof useRecoveryCodes>; onRetry: () => void }) {
  const { t } = useT();
  const tc = (key: string, vars?: Record<string, string | number>) => t(`ui.settings.codes.${key}`, vars);
  const { onDay } = useWhen();
  const left = status?.remaining ?? 0;
  const name = !status ? (failed ? t('ui.settings.unread') : t('common.loading')) : !status.generated ? tc('none') : left === 0 ? tc('usedUp') : tc('left', { count: left });
  return (
    <Group
      id="recovery-codes" title={tc('title')} hint={tc('hint')}
      foot={(
        <>
          <StepUpError flush error={flow.error} />
          {status ? <Button type="button" variant="outline" className="justify-self-start" loading={flow.busy} onClick={flow.make}>{tc(status.generated ? 'again' : 'make')}</Button>
            : failed && <Button type="button" variant="outline" className="justify-self-start" onClick={onRetry}>{t('ui.core.tryAgain')}</Button>}
        </>
      )}
    >
      <Setting name={status && left <= FEW_CODES ? <span className="font-semibold text-warn">{name}</span> : name} hint={status?.generated && status.createdAt ? tc('leftHint', { total: status.total, day: onDay(status.createdAt) }) : undefined} />
    </Group>
  );
}

/** 剛產生的復原碼。還沒複製也沒下載時，關掉以前先問一次。 */
export function CodesDialog({ codes, onClose }: { codes: string[] | null; onClose: () => void }) {
  const { t } = useT();
  const tc = (key: string) => t(`ui.settings.codes.${key}`);
  const shown = useLast(codes);
  const [state, setState] = useState<'new' | 'copied' | 'downloaded' | 'copyFailed' | 'asking'>('new');
  const kept = useRef(false);
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!codes) return;
    setState('new');
    kept.current = false;
    // 重新整理或關掉分頁也會看不到。
    const warn = (event: BeforeUnloadEvent) => { if (!kept.current) event.preventDefault(); };
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [codes]);
  const leave = () => { if (kept.current || state === 'asking') onClose(); else setState('asking'); };
  useBackToAsk(codes !== null, leave);
  if (!shown) return null;

  const text = `${shown.join('\n')}\n`;
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(text);
      kept.current = true;
      setState('copied');
    } catch { setState('copyFailed'); }
  };
  const download = () => {
    const url = URL.createObjectURL(new Blob([text], { type: 'text/plain' }));
    const link = document.createElement('a');
    link.href = url;
    link.download = 'assetpilot-recovery-codes.txt';
    link.click();
    URL.revokeObjectURL(url);
    kept.current = true;
    setState('downloaded');
  };
  return (
    <Dialog open={codes !== null} onOpenChange={(open) => { if (!open) leave(); }}>
      <DialogContent className="sm:max-w-md" showCloseButton={false} initialFocus={box}>
        <DialogHeader>
          <DialogTitle>{tc('showTitle')}</DialogTitle>
          <DialogDescription>{tc('showHint')}</DialogDescription>
        </DialogHeader>
        <div ref={box} tabIndex={-1} className="rounded-control bg-surface2 px-4 py-3 outline-none forced-colors:border">
          <ul className="grid grid-cols-[repeat(auto-fit,minmax(min(11rem,100%),1fr))] gap-x-6 gap-y-1.5" aria-label={tc('title')}>
            {shown.map((code) => <li key={code} className="font-mono text-base text-text select-all [overflow-wrap:anywhere]">{code}</li>)}
          </ul>
        </div>
        <p className="type-body text-pretty text-text2">{tc('where')}</p>
        <div className="flex flex-wrap items-center gap-2">
          <Button type="button" variant="outline" onClick={copy}><Copy aria-hidden="true" />{tc('copy')}</Button>
          <Button type="button" variant="outline" onClick={download}><Download aria-hidden="true" />{tc('download')}</Button>
          <span role="status" className="type-body text-text2">{state === 'copied' || state === 'downloaded' ? tc(state) : ''}</span>
        </div>
        {state === 'copyFailed' && <Notice role="alert">{tc('copyFailed')}</Notice>}
        {state === 'asking' && <Notice role="alert">{tc('waitTitle')}</Notice>}
        <DialogFooter>
          <Button type="button" onClick={leave}>{tc(state === 'asking' ? 'closeAnyway' : 'done')}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
