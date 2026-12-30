'use client';

import { ArrowDown, ArrowUp, ArrowUpToLine } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { SelectField } from '@/components/ui/Field';
import { ListMotion } from '@/components/ui/ListMotion';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { getActiveLedgerId } from '@/lib/clientApi';
import { ledgerApi } from '@/lib/saveOnce';
import { Failure } from '../plan/parts';
import { useSubmit } from '../plan/useSubmit';
import { moved, type Category, type Group, type Kind } from './model';

/** 一次排一層。用按鈕移動，手機、鍵盤和報讀軟體都能用，排好再一起存。每次打開都用新的 key。 */
export function Arrange({ open, kind, groups, onClose }: { open: boolean; kind: Kind; groups: readonly Group[]; onClose: () => void }) {
  const { t } = useT();
  const show = useToast();
  const { busy, failure, run } = useSubmit();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const top = `parents:${kind}`;
  const [scope, setScope] = useState(top);
  const [drafts, setDrafts] = useState<Record<string, Category[]>>({});
  const layers: Record<string, Category[]> = { [top]: groups.map(({ parent }) => parent), ...Object.fromEntries(groups.map(({ parent, children }) => [`children:${parent.id}`, children])) };
  const list = drafts[scope] ?? layers[scope] ?? [];

  const move = (from: number, to: number, button: HTMLElement) => {
    setDrafts((now) => ({ ...now, [scope]: moved(list, from, to) }));
    const row = button.closest('li');
    // 移到最上面後按鈕會停用，焦點改放到同一列還能按的那顆。
    requestAnimationFrame(() => {
      if (document.activeElement === document.body || (document.activeElement as HTMLButtonElement | null)?.disabled) row?.querySelector<HTMLButtonElement>('button:not(:disabled)')?.focus();
    });
  };
  const save = async () => {
    const done = await run(async () => {
      for (const [layer, items] of Object.entries(drafts)) await api.send('POST', '/api/categories/reorder', { scope: layer, items: items.map(({ id }, index) => ({ id, sortOrder: index + 1 })) });
    });
    if (!done) return;
    show(t('ui.categories.arrange.done'), 'success');
    onClose();
  };
  const choices = groups.filter(({ children }) => children.length > 1).map(({ parent }) => ({ value: `children:${parent.id}`, label: t('ui.categories.form.under', { name: parent.name }) }));

  return (
    <Sheet
      open={open} onOpenChange={(next) => { if (!next && !busy) onClose(); }} title={t('ui.categories.sort')} description={t('ui.categories.arrange.hint')}
      footer={<Button type="button" loading={busy} disabled={!Object.keys(drafts).length} onClick={save}>{t(failure ? 'ui.core.tryAgain' : 'ui.plan.save')}</Button>}
    >
      {choices.length > 0 && <SelectField label={t('ui.categories.arrange.which')} value={scope} disabled={busy} onChange={(event) => setScope(event.target.value)} options={[{ value: top, label: t('ui.categories.arrange.top') }, ...choices]} className="mb-3" />}
      {list.length < 2 ? <p className="type-body text-text2">{t('ui.categories.arrange.none')}</p> : (
        <ListMotion version={list.map(({ id }) => id).join()} scope={scope}><ol className="divide-y divide-line">
          {list.map(({ id, name }, index) => (
            <li key={id} data-move={id} className="flex min-h-13 flex-wrap items-center justify-end gap-x-2">
              <span className="type-row min-w-0 flex-1 basis-[7rem] py-1.5 [overflow-wrap:anywhere]">{name}</span>
              <span className="flex">
                <IconButton label={t('ui.categories.arrange.toTop', { name })} icon={<ArrowUpToLine />} disabled={busy || index === 0} onClick={(event) => move(index, 0, event.currentTarget)} />
                <IconButton label={t('ui.categories.arrange.up', { name })} icon={<ArrowUp />} disabled={busy || index === 0} onClick={(event) => move(index, index - 1, event.currentTarget)} />
                <IconButton label={t('ui.categories.arrange.down', { name })} icon={<ArrowDown />} disabled={busy || index === list.length - 1} onClick={(event) => move(index, index + 1, event.currentTarget)} />
              </span>
            </li>
          ))}
        </ol></ListMotion>
      )}
      <Failure text={failure} className="mt-4" />
    </Sheet>
  );
}
