'use client';

import { ChevronDown, CircleAlert, CircleCheck, Info, TriangleAlert } from 'lucide-react';
import { useEffect, useId, useState, type FormEvent, type ReactNode } from 'react';
import { focusIfLost } from '@/components/features/plan/parts';
import { StepUpError } from '@/components/features/settings/Reauth';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { ErrorState } from '@/components/ui/AsyncState';
import { Field } from '@/components/ui/Field';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { cn } from '@/lib/utils';
import type { ReauthNeeded } from '@/lib/reauthClient';

const TONES = {
  info: ['bg-surface2', Info, 'text-text2'],
  good: ['bg-surface2', CircleCheck, 'text-income'],
  warn: ['bg-warn-soft', TriangleAlert, 'text-warn'],
  bad: ['bg-danger-soft', CircleAlert, 'text-danger'],
} as const;

/** 說明、提醒或結果。warn 是要先知道的事，bad 是沒有成功。出現時要馬上報讀的由呼叫端給 role。 */
export function Note({ tone = 'info', children, action, role, className }: { tone?: keyof typeof TONES; children: ReactNode; action?: ReactNode; role?: 'status' | 'alert'; className?: string }) {
  const [box, Icon, color] = TONES[tone];
  return (
    <div role={role} className={cn('type-body flex gap-3 rounded-control px-3.5 py-3 text-text forced-colors:border', box, className)}>
      <Icon aria-hidden="true" strokeWidth={1.75} className={cn('mt-px size-5 shrink-0', color)} />
      <div className="min-w-0 flex-1 text-pretty [overflow-wrap:anywhere]">
        {children}
        {action && <div className="mt-2 flex flex-wrap gap-2">{action}</div>}
      </div>
    </div>
  );
}

/** 操作失敗的說明，要重新確認身分時附上按鈕。 */
export function Failure({ failure, returnTo }: { failure: string | ReauthNeeded | undefined | null | ''; returnTo?: string }) {
  if (!failure) return null;
  return typeof failure === 'string' ? <Note tone="bad" role="alert">{failure}</Note> : <StepUpError error={failure} returnTo={returnTo} />;
}

/** 一張設定卡：標題、白話說明、內容。 */
export function Panel({ title, hint, children, className, aside }: { title: ReactNode; hint?: ReactNode; children?: ReactNode; className?: string; /** 標題右邊的狀態或按鈕。 */ aside?: ReactNode }) {
  const id = useId();
  return (
    <Card aria-labelledby={id} className={cn('grid grid-cols-1 gap-4 desktop:p-6', className)}>
      <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-2">
        <div className="min-w-0 flex-1 basis-60">
          <h3 id={id} className="type-section">{title}</h3>
          {hint && <p className="type-body mt-1 max-w-[42em] text-pretty text-text2">{hint}</p>}
        </div>
        {aside}
      </div>
      {children}
    </Card>
  );
}

export interface Fact { label: ReactNode; value: ReactNode; note?: ReactNode }
/** 目前的值。左邊名稱、右邊內容，窄的時候上下排。 */
export function Values({ items, className }: { items: (Fact | false | null | undefined)[]; className?: string }) {
  return (
    <dl className={cn('ad-values', className)}>
      {items.map((item, index) => item && (
        <div key={index}>
          <dt>{item.label}</dt>
          <dd>{item.value}{item.note && <small>{item.note}</small>}</dd>
        </div>
      ))}
    </dl>
  );
}

/** 一塊資料的四種樣子。有舊的內容時先留著，另外說明沒有更新成功。 */
export function Loaded<T>({ from, children, lines = 3 }: { from: { data: T | null; error: unknown; reload: () => void }; children: (data: T) => ReactNode; lines?: number }) {
  const { t } = useT();
  if (from.data !== null) {
    return (
      <>
        {!!from.error && <Note tone="warn" role="status" action={<Button type="button" variant="outline" size="sm" onClick={from.reload}>{t('ui.core.tryAgain')}</Button>}>{t('ui.admin.stale')}</Note>}
        {children(from.data)}
      </>
    );
  }
  if (from.error) return <ErrorState className="px-0 py-6" error={from.error} onRetry={from.reload} />;
  return <Loading className="grid gap-3 py-1">{Array.from({ length: lines }, (_, index) => <Skeleton key={index} className={index % 2 ? 'h-5 w-40' : 'h-5 w-64 max-w-full'} />)}</Loading>;
}

/** 要按「存好修改」才生效的勾選。 */
export function Check({ label, hint, checked, disabled, onChange }: { label: ReactNode; hint?: ReactNode; checked: boolean; disabled?: boolean; onChange: (checked: boolean) => void }) {
  const id = useId();
  return (
    <label className="ad-check">
      <input type="checkbox" data-ui="" checked={checked} disabled={disabled} aria-labelledby={id} aria-describedby={hint ? `${id}-hint` : undefined} onChange={(event) => onChange(event.target.checked)} />
      <span className="min-w-0">
        <span id={id} className="type-row block">{label}</span>
        {hint && <span id={`${id}-hint`} className="type-sub block text-pretty text-text2">{hint}</span>}
      </span>
    </label>
  );
}

/** 表單下面的一列：存好修改，以及還沒存的提醒。 */
export function SaveBar({ dirty, busy, onReset, children }: { dirty: boolean; busy: boolean; onReset?: () => void; children?: ReactNode }) {
  const { t } = useT();
  return (
    <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
      <Button type="submit" loading={busy} disabled={!dirty && !busy}>{t('ui.plan.saveChanges')}</Button>
      {dirty && onReset && <Button type="button" variant="ghost" disabled={busy} onClick={onReset}>{t('ui.admin.undo')}</Button>}
      {children}
      {dirty && !busy && <span role="status" className="type-sub text-text2">{t('ui.admin.unsaved')}</span>}
    </div>
  );
}

export interface ConfirmProps {
  title: string;
  /** 一句話說會怎樣。 */
  description: ReactNode;
  /** 是誰、哪一項。 */
  subject?: ReactNode;
  effects?: ReactNode[];
  /** 要打出來才能按的字。 */
  word?: string;
  wordLabel?: string;
  action: string;
  danger?: boolean;
  busy: boolean;
  failure?: string | ReauthNeeded | null;
  returnTo?: string;
  children?: ReactNode;
  onConfirm: () => void;
  onClose: () => void;
}

/** 做之前先說清楚對象與後果。焦點先放在「取消」，無法復原的另外要打字。 */
export function ConfirmDialog({ title, description, subject, effects = [], word, wordLabel, action, danger = true, busy, failure, returnTo, children, onConfirm, onClose }: ConfirmProps) {
  const { t } = useT();
  const id = useId();
  const [typed, setTyped] = useState('');
  // 打開它的按鈕可能已經跟著面板或那一筆一起不見了，焦點改放到這一區的標題。
  useEffect(() => () => focusIfLost('admin-heading'), []);
  const ready = !word || typed.trim().toLowerCase() === word.toLowerCase();
  // 視窗比畫面高時不能捲到「取消」，不然一打開就看不到對象是誰。
  const focusCancel = () => { document.getElementById(`${id}-cancel`)?.focus({ preventScroll: true }); return false; };
  const submit = (event: FormEvent) => { event.preventDefault(); if (ready && !busy) onConfirm(); };
  return (
    <Dialog open onOpenChange={(open) => { if (!open && !busy) onClose(); }}>
      <DialogContent initialFocus={focusCancel} showCloseButton={!busy} className="sm:max-w-md">
        <form onSubmit={submit} noValidate aria-busy={busy} className="grid grid-cols-1 gap-4">
          <DialogHeader>
            <DialogTitle>{title}</DialogTitle>
            <DialogDescription>{description}</DialogDescription>
          </DialogHeader>
          {subject && <div className="type-row rounded-control bg-surface2 px-3.5 py-3 font-semibold [overflow-wrap:anywhere] forced-colors:border">{subject}</div>}
          {effects.length > 0 && <ul className="type-body grid list-disc gap-1.5 ps-[1.125rem] text-text2">{effects.map((effect, index) => <li key={index}>{effect}</li>)}</ul>}
          {children}
          {word && <Field label={wordLabel ?? t('ui.admin.confirm.type', { word })} autoComplete="off" autoCapitalize="none" spellCheck={false} value={typed} disabled={busy} onChange={(event) => setTyped(event.target.value)} />}
          <Failure failure={failure} returnTo={returnTo} />
          <DialogFooter>
            <Button id={`${id}-cancel`} type="button" variant="outline" disabled={busy} onClick={onClose}>{t('common.cancel')}</Button>
            <Button type="submit" variant={danger ? 'danger' : 'default'} loading={busy} disabled={!ready}>{action}</Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

/** 部署的人才需要看的設定名稱，平常收起來。 */
export function HowTo({ title, names, children }: { title?: string; names?: string[]; children: ReactNode }) {
  const { t } = useT();
  return (
    <details className="ad-howto">
      <summary>{title ?? t('ui.admin.howTo')}<ChevronDown aria-hidden="true" /></summary>
      <div className="type-body grid gap-2 pb-2 text-text2">
        <p className="text-pretty">{children}</p>
        {names && <ul className="flex flex-wrap gap-1.5">{names.map((name) => <li key={name}><code className="ad-code">{name}</code></li>)}</ul>}
      </div>
    </details>
  );
}
