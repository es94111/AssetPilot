'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { useToast } from '@/components/ui/Toast';
import { Failure, focusIfLost, useLast } from '../../plan/parts';
import { useSubmit } from '../../plan/useSubmit';

export interface Confirmation {
  title: string;
  /** 哪一個。 */
  name: string;
  /** 最後使用時間這類幫忙認出它的線索。 */
  detail: string;
  /** 做了之後什麼會停。 */
  effects: string[];
  /** 按鈕寫動作的名稱，不寫「確認」。 */
  action: string;
  work: () => Promise<unknown>;
  done: string;
  onDone: () => void;
  focusAfter: string;
}

/** 撤銷、中斷、刪除之前，說清楚是哪一個、之後什麼會停。焦點先放在取消。 */
export function ConfirmDialog({ item, onClose }: { item: Confirmation | null; onClose: () => void }) {
  const { t } = useT();
  const show = useToast();
  const shown = useLast(item);
  const { busy, failure, run, clear } = useSubmit();
  if (!shown) return null;
  const close = () => { if (!busy) { clear(); onClose(); } };
  const go = async () => {
    if (!await run(shown.work)) return;
    show(shown.done, 'success');
    onClose();
    shown.onDone();
    focusIfLost(shown.focusAfter);
  };
  return (
    <Dialog open={item !== null} onOpenChange={(open) => { if (!open) close(); }}>
      <DialogContent className="sm:max-w-md" showCloseButton={false}>
        <DialogHeader>
          <DialogTitle>{shown.title}</DialogTitle>
        </DialogHeader>
        <DialogDescription className="rounded-control bg-surface2 px-3.5 py-3 [overflow-wrap:anywhere] forced-colors:border">
          <b className="type-row block font-semibold text-text">{shown.name}</b><span className="type-sub">{shown.detail}</span>
        </DialogDescription>
        <ul className="type-body grid list-disc gap-1 ps-[1.125rem] text-text2">{shown.effects.map((effect) => <li key={effect}>{effect}</li>)}</ul>
        <Failure text={failure} />
        <DialogFooter>
          <Button type="button" variant="outline" disabled={busy} onClick={close}>{t('common.cancel')}</Button>
          <Button type="button" variant="danger" loading={busy} onClick={go}>{failure ? t('ui.core.tryAgain') : shown.action}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
