'use client';

import type { ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { SelectField } from '@/components/ui/Field';
import { accountOptions, type FormAccount, type FormContext } from './useFormContext';

/** 欄位下方的建議，按了才會填進去。 */
export function Suggest({ onClick, children }: { onClick: () => void; children: ReactNode }) {
  return (
    <button type="button" onClick={onClick} className="type-body -mb-2 inline-flex min-h-11 items-center rounded-tag text-start font-medium text-accent-text hover:underline hover:underline-offset-4 disabled:opacity-50">{children}</button>
  );
}

/** 預覽的一行：左邊名稱，右邊金額。 */
export function PreviewLine({ label, children, strong }: { label: ReactNode; children: ReactNode; strong?: boolean }) {
  return (
    <div className="flex flex-wrap items-baseline justify-between gap-x-4">
      <dt className={strong ? 'type-row font-semibold' : 'type-body text-text2'}>{label}</dt>
      <dd className={strong ? 'type-amount-mid ms-auto' : 'type-body ms-auto tabular-nums'}>{children}</dd>
    </div>
  );
}

/** 帳戶。這一筆原本的帳戶已經刪掉或停用時仍然列出來，不會存成別的。 */
export function AccountField({ context, value, onChange, label, none, error }: {
  context: FormContext; value: string; onChange: (id: string) => void; label: string; none: string; error?: string;
}) {
  const { t } = useT();
  const { accounts } = context;
  const missing = value !== '' && accounts !== null && !accounts.some((account: FormAccount) => account.id === value);
  return (
    <SelectField
      label={label} value={value} error={error} disabled={accounts === null} onChange={(event) => onChange(event.target.value)}
      options={[{ value: '', label: accounts === null ? t(context.failed ? 'ui.invest.form.unread' : 'common.loading') : none }, ...(missing ? [{ value, label: t('ui.invest.form.oldAccount') }] : []), ...accountOptions(accounts ?? [])]}
    />
  );
}

/** 帳戶或之前的紀錄讀不到。缺了這些不能檢查有沒有重複或賣超過，所以先不能存。 */
export function ContextError({ context }: { context: FormContext }) {
  const { t } = useT();
  if (!context.failed) return null;
  return (
    <div role="alert" className="flex flex-wrap items-center justify-between gap-2 rounded-control bg-warn-soft px-3.5 py-2 forced-colors:border">
      <p className="type-body min-w-0 flex-1 basis-48">{t('ui.invest.form.contextFailed')}</p>
      <Button type="button" variant="outline" onClick={context.retry}>{t('ui.core.tryAgain')}</Button>
    </div>
  );
}
