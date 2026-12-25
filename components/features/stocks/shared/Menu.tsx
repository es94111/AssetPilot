'use client';

import { Menu as BaseMenu } from '@base-ui/react/menu';
import { Check } from 'lucide-react';
import { useState, useSyncExternalStore, type ReactElement, type ReactNode } from 'react';
import { Sheet } from '@/components/ui/Sheet';
import { cn } from '@/lib/utils';

const PHONE = 'not (min-width: 37.5em)';
function subscribe(listener: () => void) {
  const query = window.matchMedia(PHONE);
  query.addEventListener('change', listener);
  return () => query.removeEventListener('change', listener);
}
const useIsPhone = () => useSyncExternalStore(subscribe, () => window.matchMedia(PHONE).matches, () => false);

export interface MenuAction {
  id: string;
  label: ReactNode;
  icon?: ReactNode;
  hint?: ReactNode;
  /** 單選清單目前選的那一個。 */
  selected?: boolean;
  danger?: boolean;
  disabled?: boolean;
  onPick: () => void;
}

const itemClass = 'type-body flex min-h-12 w-full cursor-pointer items-center gap-3 rounded-control px-3 py-2 text-start outline-none tablet:min-h-11 data-disabled:cursor-default data-disabled:opacity-50 disabled:cursor-default disabled:opacity-50';

function Item({ action }: { action: MenuAction }) {
  return (
    <>
      {action.icon && <span aria-hidden="true" className="shrink-0 [&_svg]:size-5">{action.icon}</span>}
      <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">{action.label}{action.hint && <span className="type-sub block font-normal text-text2">{action.hint}</span>}</span>
      {action.selected && <Check aria-hidden="true" className="size-4 shrink-0" />}
    </>
  );
}
const toneOf = (action: MenuAction) => (action.danger ? 'text-danger' : action.selected ? 'font-semibold text-accent-text' : 'text-text');

/** 面板收起來時會退回一筆瀏覽紀錄，等它退完再打開下一個，兩個動作才不會互相取消。 */
function afterClose(run: () => void) {
  let done = false;
  const once = () => { if (done) return; done = true; window.removeEventListener('popstate', once); setTimeout(run); };
  window.addEventListener('popstate', once);
  setTimeout(once, 250);
}

/** 一顆按鈕打開的動作清單。平板以上是浮層，手機從底部滑出。 */
export function Menu({ title, trigger, actions }: { title: string; /** 按鈕本身，例如 <IconButton>。 */ trigger: ReactElement; actions: readonly MenuAction[] }) {
  const phone = useIsPhone();
  const [open, setOpen] = useState(false);
  if (phone) {
    return (
      <>
        <span className="contents" onClick={() => setOpen(true)}>{trigger}</span>
        <Sheet open={open} onOpenChange={setOpen} title={title}>
          <ul className="-mx-3">
            {actions.map((action) => (
              <li key={action.id}>
                <button type="button" disabled={action.disabled} aria-pressed={action.selected} className={cn(itemClass, toneOf(action), 'hover:bg-surface2 focus-visible:-outline-offset-2')} onClick={() => { setOpen(false); afterClose(action.onPick); }}><Item action={action} /></button>
              </li>
            ))}
          </ul>
        </Sheet>
      </>
    );
  }
  const single = actions.some((action) => action.selected !== undefined);
  const items = actions.map((action) => (single
    ? <BaseMenu.RadioItem key={action.id} value={action.id} closeOnClick disabled={action.disabled} onClick={action.onPick} className={cn(itemClass, toneOf(action), 'data-highlighted:bg-surface2 dark:data-highlighted:bg-line forced-colors:data-highlighted:outline-2')}><Item action={action} /></BaseMenu.RadioItem>
    : <BaseMenu.Item key={action.id} disabled={action.disabled} onClick={action.onPick} className={cn(itemClass, toneOf(action), 'data-highlighted:bg-surface2 dark:data-highlighted:bg-line forced-colors:data-highlighted:outline-2')}><Item action={action} /></BaseMenu.Item>));
  return (
    <BaseMenu.Root>
      <BaseMenu.Trigger render={trigger} />
      <BaseMenu.Portal>
        <BaseMenu.Positioner side="bottom" align="end" sideOffset={6} collisionPadding={12} className="z-[60]">
          <BaseMenu.Popup aria-label={title} className="w-64 max-w-[calc(100vw-1.5rem)] rounded-card bg-raised p-2 text-text shadow-float outline-none dark:border dark:border-line forced-colors:border">
            {single ? <BaseMenu.RadioGroup value={actions.find((action) => action.selected)?.id}>{items}</BaseMenu.RadioGroup> : items}
          </BaseMenu.Popup>
        </BaseMenu.Positioner>
      </BaseMenu.Portal>
    </BaseMenu.Root>
  );
}
