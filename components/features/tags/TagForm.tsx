'use client';

import Link from 'next/link';
import { useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { Field } from '@/components/ui/Field';
import { Sheet } from '@/components/ui/Sheet';
import { Switch } from '@/components/ui/Switch';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, getActiveLedgerId } from '@/lib/clientApi';
import { createOnce, ledgerApi, Refused } from '@/lib/saveOnce';
import { ColorPicker } from '../categories/ColorPicker';
import { Failure } from '../plan/parts';
import { useSubmit } from '../plan/useSubmit';
import { NAME_MAX, nameKey, tagColor, tagHref, tagNameTaken, type Tag } from './model';

/** 新增或修改標籤。每次打開都用新的 key。 */
export function TagForm({ open, item, tags, onClose, onDelete }: { open: boolean; item: Tag | null; tags: readonly Tag[]; onClose: () => void; onDelete: (tag: Tag) => void }) {
  const { t } = useT();
  const show = useToast();
  const { canWrite } = useActiveLedger();
  const { busy, failure, run } = useSubmit();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [create] = useState(() => createOnce<Tag, { name: string; color: string }>({ api, url: '/api/tags', matches: (row, body) => nameKey(row.name) === nameKey(body.name) }));
  const [values, setValues] = useState(() => ({ name: item?.name ?? '', color: tagColor(item?.color), isActive: item?.isActive ?? true }));
  const [error, setError] = useState('');
  // 只和打開時的清單比。剛才其實有存好、只是沒收到回應時，清單更新後會有同名的，再試一次不能被擋下。
  const [before] = useState(tags);
  const update = (change: Partial<typeof values>) => { setError(''); setValues((now) => ({ ...now, ...change })); };

  async function save() {
    const name = values.name.trim();
    if (!name) return setError(t('ui.tags.form.needName'));
    if (name.length > NAME_MAX) return setError(t('ui.tags.form.tooLong'));
    if (tagNameTaken(before, item?.id ?? '', name)) return setError(t('ui.tags.form.nameUsed', { name }));
    const done = await run(async () => {
      try {
        await (item ? api.send('PUT', `/api/tags/${encodeURIComponent(item.id)}`, { ...values, name }) : create({ name, color: values.color }));
      } catch (reason) {
        if (item && reason instanceof ApiResponseError && reason.status === 404) throw new Refused(t('ui.tags.form.gone'));
        throw reason;
      }
    });
    if (!done) return;
    show(t(item ? 'ui.categories.form.updated' : 'ui.categories.form.created', { name }), 'success');
    onClose();
  }

  return (
    <Sheet
      open={open && canWrite} onOpenChange={(next) => { if (!next && !busy) onClose(); }} title={t(item ? 'ui.tags.edit' : 'ui.tags.add')}
      footer={(
        <>
          {item && <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={busy} onClick={() => onDelete(item)}>{t('ui.plan.delete')}</Button>}
          <Button type="submit" form="tag-form" loading={busy}>{t(failure ? 'ui.core.tryAgain' : item ? 'ui.plan.saveChanges' : 'ui.plan.save')}</Button>
        </>
      )}
    >
      <form id="tag-form" noValidate onSubmit={(event) => { event.preventDefault(); void save(); }}>
        <fieldset disabled={busy} className="min-w-0 space-y-5">
          {item && (
            <p className="type-body -mt-1 flex flex-wrap items-center gap-x-3 text-text2">
              {item.usageCount ? t('ui.tags.form.used', { count: item.usageCount.toLocaleString() }) : t('ui.tags.unused')}
              {item.usageCount > 0 && <Link href={tagHref(item.id)} className={buttonVariants({ variant: 'link', className: 'min-h-12 px-0' })}>{t('ui.categories.form.see')}</Link>}
            </p>
          )}
          <div className="flex items-start gap-3">
            <CategoryIcon name="" color={values.color} className="mt-[1.875rem] tablet:mt-7" />
            <Field label={t('ui.tags.form.name')} value={values.name} error={error} maxLength={NAME_MAX} autoComplete="off" className="flex-1" onChange={(event) => update({ name: event.target.value })} />
          </div>
          <ColorPicker value={values.color} auto={false} onChange={(color) => update({ color })} />
          {item && <Switch label={t('ui.tags.form.active')} hint={t('ui.tags.form.activeHint')} checked={values.isActive} onChange={(isActive) => update({ isActive })} />}
        </fieldset>
        <Failure text={failure} className="mt-5" />
      </form>
    </Sheet>
  );
}
