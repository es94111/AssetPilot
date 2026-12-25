'use client';

import Link from 'next/link';
import { useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { Field, SelectField } from '@/components/ui/Field';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, getActiveLedgerId } from '@/lib/clientApi';
import { createOnce, ledgerApi, Refused } from '@/lib/saveOnce';
import { Failure } from '../plan/parts';
import { useSubmit } from '../plan/useSubmit';
import { ColorPicker } from './ColorPicker';
import { AUTO, categoryHref, groupCategories, nameTaken, usedBy, type Category, type Kind, type UsedCategory } from './model';

export interface CategoryFormProps {
  open: boolean;
  item: Category | null;
  /** 新增時先選好的種類與父分類。 */
  kind: Kind;
  parentId?: string;
  categories: readonly UsedCategory[];
  onClose: () => void;
  onDelete: (category: Category) => void;
  onAddChild: (parent: Category) => void;
}

/** 新增或修改分類。每次打開都用新的 key。 */
export function CategoryForm({ open, item, kind, parentId = '', categories, onClose, onDelete, onAddChild }: CategoryFormProps) {
  const { t } = useT();
  const show = useToast();
  const { canWrite } = useActiveLedger();
  const { busy, failure, run } = useSubmit();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [create] = useState(() => createOnce<Category, { name: string; type: Kind; color: string; parentId: string }>({
    api, url: '/api/categories', matches: (row, body) => row.name === body.name && row.type === body.type && (row.parentId || '') === body.parentId,
  }));
  const [values, setValues] = useState(() => ({ name: item?.name ?? '', type: item?.type ?? kind, color: item?.color ?? AUTO, parentId: item?.parentId || parentId }));
  const [error, setError] = useState('');
  // 只和打開時的清單比。剛才其實有存好、只是沒收到回應時，清單更新後會有同名的，再試一次不能被擋下。
  const [before] = useState(categories);
  const update = (change: Partial<typeof values>) => { setError(''); setValues((now) => ({ ...now, ...change })); };

  const id = item?.id ?? '';
  const { total, year } = usedBy(categories, id);
  const hasChildren = Boolean(id) && categories.some((category) => category.parentId === id);
  const parents = groupCategories(categories, values.type).map(({ parent }) => parent).filter((parent) => parent.id !== id && !parent.parentId);
  const parent = parents.find((option) => option.id === values.parentId);
  // 交易的支出、收入不會跟著分類改，用過的分類換種類會對不起來。
  const kindFree = !item || (total === 0 && !hasChildren);

  async function save() {
    const body = { name: values.name.trim(), type: values.type, color: values.color, parentId: parent?.id ?? '' };
    if (!body.name) return setError(t('ui.categories.form.needName'));
    if (nameTaken(before, { id, ...body })) return setError(t('ui.categories.form.nameUsed', { name: body.name }));
    const done = await run(async () => {
      try {
        await (item ? api.send('PUT', `/api/categories/${encodeURIComponent(id)}`, body) : create(body));
      } catch (reason) {
        if (item && reason instanceof ApiResponseError && reason.status === 404) throw new Refused(t('ui.categories.form.gone'));
        throw reason;
      }
    });
    if (!done) return;
    show(t(item ? 'ui.categories.form.updated' : 'ui.categories.form.created', { name: body.name }), 'success');
    onClose();
  }

  return (
    <Sheet
      open={open && canWrite} onOpenChange={(next) => { if (!next && !busy) onClose(); }} title={t(item ? 'ui.categories.edit' : 'ui.categories.add')}
      footer={(
        <>
          {item && <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={busy} onClick={() => onDelete(item)}>{t('ui.plan.delete')}</Button>}
          <Button type="submit" form="category-form" loading={busy}>{t(failure ? 'ui.core.tryAgain' : item ? 'ui.plan.saveChanges' : 'ui.plan.save')}</Button>
        </>
      )}
    >
      <form id="category-form" noValidate onSubmit={(event) => { event.preventDefault(); void save(); }}>
        <fieldset disabled={busy} className="min-w-0 space-y-5">
          {item && (
            <p className="type-body -mt-1 flex flex-wrap items-center gap-x-3 text-text2">
              {total === 0 ? t('ui.categories.form.unused')
                : t('ui.categories.form.used', { year: year.toLocaleString(), total: total.toLocaleString() })}
              {total > 0 && <Link href={categoryHref(id)} className={buttonVariants({ variant: 'link', className: 'min-h-12 px-0' })}>{t('ui.categories.form.see')}</Link>}
            </p>
          )}
          {!item && !parentId && <Segmented label={t('ui.categories.kind')} value={values.type} onChange={(type) => update({ type, parentId: '' })} className="w-full" options={[{ value: 'expense', label: t('features.common.expense') }, { value: 'income', label: t('features.common.income') }]} />}
          <div className="flex items-start gap-3">
            <CategoryIcon name={values.name} parent={parent?.name} color={values.color} kind={values.type} className="mt-[1.875rem] tablet:mt-7" />
            <Field label={t('ui.categories.form.name')} value={values.name} error={error} hint={t('ui.categories.form.iconHint')} maxLength={50} autoComplete="off" className="flex-1" onChange={(event) => update({ name: event.target.value })} />
          </div>
          <SelectField
            label={t('ui.categories.form.parent')} value={parent?.id ?? ''} disabled={hasChildren} hint={t(hasChildren ? 'ui.categories.form.hasChildren' : 'ui.categories.form.parentHint')}
            onChange={(event) => update({ parentId: event.target.value })}
            options={[{ value: '', label: t('ui.categories.form.top') }, ...parents.map((option) => ({ value: option.id, label: t('ui.categories.form.under', { name: option.name }) }))]}
          />
          <ColorPicker value={values.color} onChange={(color) => update({ color })} />
          {item && kindFree && <Segmented label={t('ui.categories.kind')} value={values.type} onChange={(type) => update({ type, parentId: '' })} className="w-full" options={[{ value: 'expense', label: t('features.common.expense') }, { value: 'income', label: t('features.common.income') }]} />}
          {item && !item.parentId && <Button type="button" variant="outline" onClick={() => onAddChild(item)}>{t('ui.categories.form.addChild')}</Button>}
        </fieldset>
        <Failure text={failure} className="mt-5" />
      </form>
    </Sheet>
  );
}
