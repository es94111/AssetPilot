'use client';

import { TriangleAlert } from 'lucide-react';
import { useRef, useState, type ReactNode, type Ref } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { AmountInput, type AmountHandle } from '@/components/features/transactions/form/AmountInput';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { controlClass, FieldFrame, type FieldFrameProps } from '@/components/ui/Field';
import { useToast } from '@/components/ui/Toast';
import { EditConflict } from '@/lib/saveEdit';
import { cn } from '@/lib/utils';
import { useSubmit } from './useSubmit';

/** 金額欄位。自動加千分位，也可以打算式。value 是沒有千分位的文字。 */
export function AmountField({ value, onChange, unit = 'NT$', inputRef, onBlur, ...frame }: FieldFrameProps & {
  value: string;
  onChange: (value: string) => void;
  /** 前面的幣別。 */
  unit?: string;
  inputRef?: Ref<AmountHandle>;
  onBlur?: () => void;
}) {
  return (
    <FieldFrame {...frame}>
      {(control) => (
        <span className="relative block">
          <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 start-3.5 flex items-center text-sm text-text2">{unit}</span>
          <AmountInput
            ref={inputRef} {...control} value={value} onChange={onChange} onBlur={onBlur} inputMode="decimal" autoComplete="off" enterKeyHint="done"
            className={cn(controlClass, 'ps-[3.25rem] font-semibold tabular-nums')} data-ui=""
          />
        </span>
      )}
    </FieldFrame>
  );
}

/** 一組「名稱：數字」。手機兩欄，欄數不夠時自動換行。 */
export function Facts({ items, className }: { items: { label: ReactNode; value: ReactNode; note?: ReactNode }[]; className?: string }) {
  return (
    <dl className={cn('grid grid-cols-[repeat(auto-fit,minmax(min(var(--fact,8.5rem),100%),1fr))] gap-x-4 gap-y-3', className)}>
      {items.map((item, index) => (
        <div key={index} className="min-w-0">
          <dt className="type-sub text-text2">{item.label}</dt>
          <dd className="type-row font-semibold tabular-nums [overflow-wrap:anywhere]">{item.value}</dd>
          {item.note && <dd className="type-sub text-text2">{item.note}</dd>}
        </div>
      ))}
    </dl>
  );
}

/** 需要留意的一段話，可以接一顆按鈕。 */
export function Notice({ children, action, role, className }: { children: ReactNode; action?: ReactNode; role?: 'alert' | 'status'; className?: string }) {
  return (
    <div role={role} className={cn('flex flex-wrap items-center gap-x-3 gap-y-2 rounded-control bg-warn-soft px-3.5 py-2.5 forced-colors:border', className)}>
      <TriangleAlert aria-hidden="true" strokeWidth={1.75} className="size-5 shrink-0 text-warn" />
      <p className="type-body min-w-0 flex-1 basis-40 text-pretty text-text">{children}</p>
      {action}
    </div>
  );
}

/** 送出失敗的說明。內容都還在，按鈕會變成「再試一次」。 */
export function Failure({ text, className }: { text: string; className?: string }) {
  return text ? <Notice role="alert" className={className}>{text}</Notice> : null;
}

/** 面板關閉時還會看得到一下，內容要留著，不能先變成空的。 */
export function useLast<T>(value: T | null): T | null {
  const last = useRef(value);
  if (value !== null) last.current = value;
  return value ?? last.current;
}

export interface Deletion {
  title: string;
  /** 哪一筆。 */
  name: ReactNode;
  detail?: ReactNode;
  amount?: ReactNode;
  /** 刪了之後會怎樣，不會怎樣。 */
  effects: string[];
  /** 找不到（別處已經刪掉）當成刪好了。 */
  remove: () => Promise<unknown>;
  /** 別的地方剛改過時，改用現在的內容再問一次。 */
  renew?: (latest: any) => Deletion;
  done: string;
  onDeleted: () => void;
  /** 原本的按鈕不見了，焦點改放到這個元素（id）。 */
  focusAfter: string;
}

/** 視窗關掉後焦點沒有地方可以回去時，放到 id，不然鍵盤和報讀軟體會從頁面最上面重來。 */
export function focusIfLost(id: string) {
  window.setTimeout(() => {
    const active = document.activeElement;
    if (active && active !== document.body) return;
    const target = document.getElementById(id) ?? document.querySelector('h1');
    if (target && !target.hasAttribute('tabindex')) target.setAttribute('tabindex', '-1');
    target?.focus({ preventScroll: true });
  }, 400);
}

/** 刪除前說清楚是哪一筆、多少錢、之後會怎樣。伺服器沒有復原。 */
export function DeleteDialog({ item, onClose }: { item: Deletion | null; onClose: () => void }) {
  const [renewed, setRenewed] = useState<{ from: Deletion; to: Deletion } | null>(null);
  const opened = useLast(item), changed = renewed !== null && renewed.from === opened;
  const shown = changed ? renewed.to : opened;
  const { busy, failure, run, clear } = useSubmit();
  const { t } = useT();
  const show = useToast();
  if (!shown) return null;
  const close = () => { if (!busy) { clear(); onClose(); } };
  const remove = async () => {
    let latest: Deletion | null = null;
    const done = await run(() => shown.remove().catch((error: unknown) => {
      if (!(error instanceof EditConflict && shown.renew)) throw error;
      latest = shown.renew(error.latest);
    }));
    if (!done) return;
    if (latest) { setRenewed({ from: opened!, to: latest }); return; }
    show(shown.done, 'success');
    onClose();
    shown.onDeleted();
    focusIfLost(shown.focusAfter);
  };
  return (
    <Dialog open={item !== null} onOpenChange={(open) => { if (!open) close(); }}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>{shown.title}</DialogTitle>
          <DialogDescription>{t('ui.plan.noUndo')}</DialogDescription>
        </DialogHeader>
        <div className="flex items-center gap-3 rounded-control bg-surface2 px-3.5 py-3 forced-colors:border">
          <p className="min-w-0 flex-1 [overflow-wrap:anywhere]">
            <b className="type-row block font-semibold">{shown.name}</b>
            {shown.detail && <span className="type-sub text-text2">{shown.detail}</span>}
          </p>
          {shown.amount !== undefined && <span className="type-amount-row shrink-0">{shown.amount}</span>}
        </div>
        <ul className="type-body grid list-disc gap-1 ps-[1.125rem] text-text2">{shown.effects.map((effect) => <li key={effect}>{effect}</li>)}</ul>
        {changed && !failure && <Notice role="alert">{t('ui.plan.deleteChanged')}</Notice>}
        <Failure text={failure} />
        <DialogFooter>
          <Button type="button" variant="outline" disabled={busy} onClick={close}>{t('common.cancel')}</Button>
          <Button type="button" variant="danger" loading={busy} onClick={remove}>{t(failure ? 'ui.core.tryAgain' : 'ui.plan.delete')}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
