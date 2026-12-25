'use client';

import { Popover } from '@base-ui/react/popover';
import { Check, ChevronDown, X } from 'lucide-react';
import { useRef, useState, type KeyboardEvent, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { SearchField } from '@/components/ui/Field';
import { Sheet } from '@/components/ui/Sheet';
import { cn } from '@/lib/utils';
import { groupCategories, type Category } from './model';
import { useIsPhone } from './urlState';

/** 選單裡用上下鍵移動，和系統的選單一樣。 */
export function moveInMenu(event: KeyboardEvent<HTMLElement>) {
  if (event.nativeEvent.isComposing || (event.key !== 'ArrowDown' && event.key !== 'ArrowUp')) return;
  const items = [...event.currentTarget.querySelectorAll<HTMLElement>('[data-menu-item]')];
  const at = items.indexOf(document.activeElement as HTMLElement);
  const next = items[at + (event.key === 'ArrowDown' ? 1 : -1)];
  if (!next) return;
  event.preventDefault();
  next.focus();
}

export function MenuItem({ selected, onPick, children, hint, indent, icon }: {
  selected?: boolean; onPick: () => void; children: ReactNode; hint?: ReactNode; indent?: boolean; icon?: ReactNode;
}) {
  return (
    <button
      type="button" data-menu-item="" aria-pressed={selected} onClick={onPick}
      className={cn(
        'type-body flex min-h-12 w-full cursor-pointer items-center gap-2.5 rounded-control px-3 py-2 text-start text-text hover:bg-surface2 focus-visible:bg-surface2 focus-visible:-outline-offset-2 tablet:min-h-11',
        selected && 'font-semibold text-accent-text', indent && 'ps-6',
      )}
    >
      {icon}
      <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">{children}</span>
      {hint && <span className="type-sub shrink-0 text-text2">{hint}</span>}
      {selected && <Check aria-hidden="true" className="size-4 shrink-0" />}
    </button>
  );
}

export function MenuPopup({ label, children, align = 'start' }: { label: string; children: ReactNode; align?: 'start' | 'end' }) {
  return (
    <Popover.Portal>
      <Popover.Positioner side="bottom" align={align} sideOffset={6} collisionPadding={12} className="tx-pop-place">
        <Popover.Popup className="tx-pop" aria-label={label} onKeyDown={moveInMenu}>{children}</Popover.Popup>
      </Popover.Positioner>
    </Popover.Portal>
  );
}

/** 篩選標籤：按左邊改條件，按 ✕ 拿掉。沒有選的時候只有一顆按鈕。 */
export function FilterChip({ name, value, onClear, children }: {
  name: string;
  /** 目前的條件，沒有就是還沒篩選。 */
  value?: string;
  onClear?: () => void;
  children: (close: () => void) => ReactNode;
}) {
  const { t } = useT();
  const [open, setOpen] = useState(false);
  const phone = useIsPhone();
  const active = Boolean(value);
  const title = t('ui.tx.filterBy', { name });
  const trigger = {
    className: 'tx-chip-main', 'aria-label': active ? `${name}：${value}` : undefined,
    children: (
      <>
        <span className="min-w-0 [overflow-wrap:anywhere]">{active ? value : name}</span>
        {!active && <ChevronDown aria-hidden="true" className="size-4 shrink-0" />}
      </>
    ),
  };
  const chip = (button: ReactNode) => (
    <span className={cn('tx-chip', active && 'is-on')}>
      {button}
      {active && onClear && <ClearChip name={name} onClear={onClear} />}
    </span>
  );
  // 手機的畫面放不下浮層，會蓋到導覽列，改從底部滑出。
  if (phone) {
    return (
      <>
        {chip(<button type="button" aria-haspopup="dialog" aria-expanded={open} onClick={() => setOpen(true)} {...trigger} />)}
        <Sheet open={open} onOpenChange={setOpen} title={title} className="tx-sheet tx-filter-sheet">
          <div onKeyDown={moveInMenu}>{children(() => setOpen(false))}</div>
        </Sheet>
      </>
    );
  }
  return (
    <Popover.Root open={open} onOpenChange={setOpen}>
      {chip(<Popover.Trigger {...trigger} />)}
      <MenuPopup label={title}>{children(() => setOpen(false))}</MenuPopup>
    </Popover.Root>
  );
}

function ClearChip({ name, onClear }: { name: string; onClear: () => void }) {
  const { t } = useT();
  const label = t('ui.tx.clearFilter', { name });
  return (
    <button type="button" className="tx-chip-clear" aria-label={label} title={label} onClick={onClear}>
      <X aria-hidden="true" strokeWidth={2} className="size-4" />
    </button>
  );
}

/** 「更多篩選」裡設定的條件，套用後各自一顆，可以單獨拿掉。按文字會回到更多篩選去改。 */
export function AppliedChip({ children, onEdit, onClear }: { children: string; onEdit: () => void; onClear: () => void }) {
  return (
    <span className="tx-chip is-on">
      <button type="button" className="tx-chip-main" onClick={onEdit}>{children}</button>
      <ClearChip name={children} onClear={onClear} />
    </span>
  );
}

/** 帳戶多的時候，選單最上面有搜尋框。 */
const SEARCH_FROM = 9;

export function OptionList({ options, value, onPick, searchLabel }: {
  options: { id: string; name: string; hint?: string }[]; value: string; onPick: (id: string) => void; searchLabel: string;
}) {
  const { t } = useT();
  const [query, setQuery] = useState('');
  const shown = options.filter((option) => option.name.toLowerCase().includes(query.trim().toLowerCase()));
  return (
    <>
      {options.length >= SEARCH_FROM && <SearchField label={searchLabel} value={query} onChange={setQuery} className="mb-1" />}
      {shown.map((option) => (
        <MenuItem key={option.id} selected={option.id === value} hint={option.hint} onPick={() => onPick(option.id)}>{option.name}</MenuItem>
      ))}
      {shown.length === 0 && <p className="type-body px-3 py-4 text-text2">{t('ui.tx.noMatch')}</p>}
    </>
  );
}

/**
 * 選分類。filter：父分類也能選，代表整組；assign：把交易放進去，只能選子分類（或沒有子分類的）。
 */
export function CategoryList({ categories, kind, value, onPick, mode, extra }: {
  categories: Category[]; kind?: Category['type']; value: string; onPick: (id: string) => void; mode: 'filter' | 'assign';
  /** 放在最上面的選項，例如「未分類」。 */
  extra?: { id: string; name: string }[];
}) {
  const { t } = useT();
  const [query, setQuery] = useState('');
  const list = useRef<HTMLDivElement>(null);
  const words = query.trim().toLowerCase();
  const matches = (name: string) => name.toLowerCase().includes(words);
  const groups = groupCategories(categories, kind).map(({ parent, children }) => ({
    parent, children: matches(parent.name) ? children : children.filter((child) => matches(child.name)),
    alone: children.length === 0,
  })).filter(({ parent, children }) => children.length > 0 || matches(parent.name));
  return (
    <div ref={list}>
      <SearchField label={t('ui.tx.findCategory')} value={query} onChange={setQuery} className="mb-1" />
      {!words && extra?.map((item) => <MenuItem key={item.id} selected={item.id === value} onPick={() => onPick(item.id)}>{item.name}</MenuItem>)}
      {groups.map(({ parent, children, alone }) => (
        <div key={parent.id} role="group" aria-label={parent.name}>
          {mode === 'filter' || alone ? (
            <MenuItem selected={parent.id === value} onPick={() => onPick(parent.id)} hint={!alone && t('ui.tx.wholeGroup')}>{parent.name}</MenuItem>
          ) : <p className="type-sub px-3 pt-3 pb-1 font-semibold text-text2">{parent.name}</p>}
          {children.map((child) => <MenuItem key={child.id} indent={mode === 'filter'} selected={child.id === value} onPick={() => onPick(child.id)}>{child.name}</MenuItem>)}
        </div>
      ))}
      {words && groups.length === 0 && <p className="type-body px-3 py-4 text-text2">{t('ui.tx.noMatch')}</p>}
    </div>
  );
}
