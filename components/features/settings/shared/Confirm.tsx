'use client';

import { useRef, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { useToast } from '@/components/ui/Toast';
import { focusIfLost, Notice, useLast } from '../../plan/parts';
import { StepUpError } from '../Reauth';
import { useAct } from './act';

export interface Confirmation {
  title: string;
  /** 是哪一個：裝置、成員、邀請。 */
  name?: ReactNode;
  detail?: ReactNode;
  /** 按下去會怎樣、不會怎樣。 */
  effects?: string[];
  /** 現在不能做的原因。有值時只能關掉。 */
  blocked?: ReactNode;
  /** 按鈕的文字，寫要做的事，不寫「確認」。 */
  action: string;
  /** 會刪除、讓別人進不來，或不能復原。 */
  danger?: boolean;
  run: () => Promise<unknown>;
  done?: string;
  onDone?: () => void;
  /** 沒收到回應時說什麼。 */
  unsure?: string;
  onUnsure?: () => void;
  /** 原本的按鈕不見了，焦點改放到這個元素（id）。 */
  focusAfter?: string;
}

/** 動手前說清楚會影響什麼。一打開焦點在「先不要」，手滑按 Enter 也不會做下去。 */
export function ConfirmDialog({ item, onClose }: { item: Confirmation | null; onClose: () => void }) {
  const shown = useLast(item);
  const { t } = useT();
  const toast = useToast();
  const buttons = useRef<HTMLDivElement>(null);
  const { busy, error, run, clear } = useAct(shown?.onUnsure);
  if (!shown) return null;
  const close = () => { if (!busy) { clear(); onClose(); } };
  const act = async () => {
    if (!await run(shown.run, shown.unsure)) return;
    if (shown.done) toast(shown.done, 'success');
    onClose();
    shown.onDone?.();
    if (shown.focusAfter) focusIfLost(shown.focusAfter);
  };
  return (
    <Dialog open={item !== null} onOpenChange={(open) => { if (!open) close(); }}>
      <DialogContent className="sm:max-w-md" initialFocus={() => buttons.current?.querySelector('button') ?? true}>
        <DialogHeader>
          <DialogTitle className="[overflow-wrap:anywhere]">{shown.title}</DialogTitle>
          <DialogDescription className={shown.name ? undefined : 'sr-only'}>
            {shown.name ? <><b className="font-semibold text-text [overflow-wrap:anywhere]">{shown.name}</b>{shown.detail && <span className="block">{shown.detail}</span>}</> : shown.title}
          </DialogDescription>
        </DialogHeader>
        {shown.blocked
          ? <Notice>{shown.blocked}</Notice>
          : shown.effects && <ul className="type-body grid list-disc gap-1 ps-[1.125rem] text-text2">{shown.effects.map((effect) => <li key={effect}>{effect}</li>)}</ul>}
        <StepUpError flush error={error} />
        <DialogFooter ref={buttons}>
          <Button type="button" variant="outline" disabled={busy} onClick={close}>{t(shown.blocked ? 'common.close' : 'ui.settings.notNow')}</Button>
          {!shown.blocked && <Button type="button" variant={shown.danger ? 'danger' : 'default'} loading={busy} onClick={act}>{shown.action}</Button>}
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
