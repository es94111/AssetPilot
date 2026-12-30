'use client';

import { Popover } from '@base-ui/react/popover';
import { ArrowDown, ArrowDownWideNarrow, ArrowUp, ArrowUpToLine, Check } from 'lucide-react';
import { useRef, useState } from 'react';
import { Button, IconButton } from '@/components/ui/button';
import { ListMotion } from '@/components/ui/ListMotion';
import { Sheet } from '@/components/ui/Sheet';
import { useIsPhone } from '../../transactions/list/urlState';
import { moveInMenu } from '../../transactions/list/FilterMenu';
import { groupAccounts, type Account, type Arrangement, type SortBy } from '../model';
import { useWords } from '../words';

const CHOICES: SortBy[] = ['manual', 'balance', 'name'];

/** 每一組裡面怎麼排。手機用底部面板，其他是小選單。 */
export function SortMenu({ accounts, arrangement, onChange }: { accounts: Account[]; arrangement: Arrangement; onChange: (next: Arrangement) => void }) {
  const { t } = useWords();
  const phone = useIsPhone();
  const [open, setOpen] = useState(false);
  const [arranging, setArranging] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const nameOf = (sort: SortBy) => t(sort === 'manual' && !arrangement.ids.length ? 'ui.accounts.sort.added' : `ui.accounts.sort.${sort}`);
  const current = nameOf(arrangement.sort);
  const pick = (sort: SortBy) => { onChange({ ...arrangement, sort }); setOpen(false); };
  const items = (
    <>
      {CHOICES.map((sort) => (
        <button key={sort} type="button" data-menu-item="" aria-pressed={arrangement.sort === sort} onClick={() => pick(sort)} className="acct-menu-item">
          <span className="flex-1">{nameOf(sort)}</span>
          {arrangement.sort === sort && <Check aria-hidden="true" className="size-4 shrink-0" />}
        </button>
      ))}
      <button type="button" data-menu-item="" onClick={() => { setOpen(false); setArranging(true); }} className="acct-menu-item border-t border-line">{t('ui.accounts.sort.arrange')}</button>
    </>
  );
  const label = { 'aria-label': t('ui.accounts.sort.label', { name: current }), className: 'acct-sort' };
  const face = <><ArrowDownWideNarrow aria-hidden="true" strokeWidth={1.75} />{current}</>;
  return (
    <>
      {phone ? (
        <>
          <button ref={button} type="button" {...label} aria-haspopup="dialog" onClick={() => setOpen(true)}>{face}</button>
          <Sheet open={open} onOpenChange={setOpen} title={t('ui.accounts.sort.title')}><div className="-mx-3">{items}</div></Sheet>
        </>
      ) : (
        <Popover.Root open={open} onOpenChange={setOpen}>
          <Popover.Trigger ref={button} {...label}>{face}</Popover.Trigger>
          <Popover.Portal>
            <Popover.Positioner side="bottom" align="end" sideOffset={6} collisionPadding={12} className="z-40">
              <Popover.Popup className="acct-menu" aria-label={t('ui.accounts.sort.title')} onKeyDown={moveInMenu}>{items}</Popover.Popup>
            </Popover.Positioner>
          </Popover.Portal>
        </Popover.Root>
      )}
      <Arrange open={arranging} onClose={() => setArranging(false)} accounts={accounts} arrangement={arrangement} onChange={onChange} />
    </>
  );
}

/** 自己排：只在同一組裡移動，用按鈕，鍵盤和報讀軟體都能用。每動一次就存。 */
function Arrange({ open, onClose, accounts, arrangement, onChange }: { open: boolean; onClose: () => void; accounts: Account[]; arrangement: Arrangement; onChange: (next: Arrangement) => void }) {
  const { t } = useWords();
  // 從現在看到的順序開始排，選「餘額」再來調整時不會整個跳掉。
  const groups = groupAccounts(accounts, arrangement, []);
  const move = (group: number, from: number, to: number, button: HTMLElement) => {
    const lists = groups.map(({ accounts: members }) => members.map(({ id }) => id));
    const [id] = lists[group].splice(from, 1);
    lists[group].splice(to, 0, id);
    onChange({ sort: 'manual', ids: lists.flat() });
    const row = button.closest('li');
    // 移到最上面後按鈕會停用，焦點改放到同一列還能按的那顆。
    requestAnimationFrame(() => {
      if (document.activeElement === document.body || (document.activeElement as HTMLButtonElement | null)?.disabled) row?.querySelector<HTMLButtonElement>('button:not(:disabled)')?.focus();
    });
  };
  return (
    <Sheet open={open} onOpenChange={(next) => { if (!next) onClose(); }} title={t('ui.accounts.sort.arrange')} description={t('ui.accounts.sort.device')} footer={<Button type="button" onClick={onClose}>{t('ui.accounts.sort.done')}</Button>}>
      <ListMotion version={groups.flatMap((group) => group.accounts.map(({ id }) => id)).join()} scope="arrange">{groups.map((group, at) => (
        <section key={group.id} className="mb-5">
          <h3 className="type-body mb-1 font-semibold text-text2">{t(`ui.accounts.group.${group.id}`)}</h3>
          <ol className="divide-y divide-line">
            {group.accounts.map(({ id, name }, i) => (
              <li key={id} data-move={id} className="flex min-h-13 flex-wrap items-center justify-end gap-x-2">
                <span className="type-row min-w-0 flex-1 basis-[7rem] py-1.5 [overflow-wrap:anywhere]">{name}</span>
                <span className="flex">
                  <IconButton label={t('ui.accounts.sort.top', { name })} icon={<ArrowUpToLine />} disabled={i === 0} onClick={(event) => move(at, i, 0, event.currentTarget)} />
                  <IconButton label={t('ui.accounts.sort.up', { name })} icon={<ArrowUp />} disabled={i === 0} onClick={(event) => move(at, i, i - 1, event.currentTarget)} />
                  <IconButton label={t('ui.accounts.sort.down', { name })} icon={<ArrowDown />} disabled={i === group.accounts.length - 1} onClick={(event) => move(at, i, i + 1, event.currentTarget)} />
                </span>
              </li>
            ))}
          </ol>
        </section>
      ))}</ListMotion>
    </Sheet>
  );
}
