'use client';

import { useId, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Sheet } from '@/components/ui/Sheet';
import { StepUpError } from '../Reauth';
import type { useAct } from './act';

/** 改一個值的面板。儲存中不能關，失敗時填的內容留著。 */
export function EditSheet({ open, title, description, act, onClose, onSubmit, submit, danger, children }: {
  open: boolean; title: string; description?: string; act: ReturnType<typeof useAct>; onClose: () => void; onSubmit: () => void; children: ReactNode;
  /** 送出按鈕的文字，預設「存好」。 */
  submit?: string;
  /** 左邊的刪除、移除。 */
  danger?: { label: string; onClick: () => void };
}) {
  const { t } = useT();
  const id = useId();
  const close = () => { if (!act.busy) { act.clear(); onClose(); } };
  return (
    <Sheet
      open={open} onOpenChange={(next) => { if (!next) close(); }} title={title} description={description}
      footer={(
        <>
          {danger && <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={act.busy} onClick={danger.onClick}>{danger.label}</Button>}
          <Button type="button" variant="outline" disabled={act.busy} onClick={close}>{t('common.cancel')}</Button>
          <Button type="submit" form={id} loading={act.busy}>{act.error ? t('ui.core.tryAgain') : submit ?? t('ui.settings.profile.save')}</Button>
        </>
      )}
    >
      <form id={id} noValidate className="grid gap-4" onSubmit={(event) => { event.preventDefault(); if (!act.busy) onSubmit(); }}>
        <fieldset disabled={act.busy} className="grid min-w-0 gap-4">{children}</fieldset>
        <StepUpError flush error={act.error} />
      </form>
    </Sheet>
  );
}
