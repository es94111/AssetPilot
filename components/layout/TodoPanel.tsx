'use client';

import { CalendarClock, ChevronRight, CloudUpload, Mail, ReceiptText, Settings, TriangleAlert, TrendingDown } from 'lucide-react';
import Link from 'next/link';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogTitle } from '@/components/ui/dialog';
import { INVITED_PATH, inviterOf } from '@/components/features/ledgers/invites/model';
import { useWhen } from '@/components/features/settings/shared/when';
import { useT } from '@/components/i18n/I18nProvider';
import type { NavIcon } from './navIcons';
import type { Todo } from './useTodo';

type Item = { id: string; icon: NavIcon; title: string; hint: string; href: string };

const shortDate = (iso: string) => iso.slice(5).split('-').map(Number).join('/');

/** 鈴鐺打開的清單。每一列都是一件可以馬上去做的事，點了就到那裡。 */
export default function TodoPanel({ open, onClose, todo }: { open: boolean; onClose: () => void; todo: Todo & { reload: () => void } }) {
  const { t } = useT();
  const { until } = useWhen();
  const { invites: [invite, ...others], unverified } = todo;
  const items: Item[] = [
    ...(invite ? [{
      id: 'invites', icon: Mail, href: INVITED_PATH,
      ...(others.length
        ? { title: t('ui.shell.todo.invites', { count: others.length + 1 }), hint: todo.invites.map(({ ledgerName }) => ledgerName).join('、') }
        : { title: t('ui.ledgers.join.from', { name: inviterOf(invite), ledger: invite.ledgerName }), hint: t('ui.shell.todo.inviteHint', { when: until(invite.expiresAt) }) }),
    }] : []),
    ...(unverified ? [{ id: 'unverified', icon: Mail, title: t('ui.ledgers.join.unverifiedTitle'), hint: t('ui.ledgers.join.unverified'), href: INVITED_PATH }] : []),
    ...(todo.failed ? [{ id: 'failed', icon: TriangleAlert, title: t('ui.shell.todo.failed', { count: todo.failed }), hint: t('ui.shell.todo.failedHint'), href: '/finance/transactions' }] : []),
    ...(todo.waiting ? [{ id: 'waiting', icon: CloudUpload, title: t('ui.shell.todo.waiting', { count: todo.waiting }), hint: t('ui.shell.todo.waitingHint'), href: '/finance/transactions' }] : []),
    ...(todo.shortfall ? [{ id: 'shortfall', icon: TrendingDown, title: t('ui.shell.todo.shortfall', { date: shortDate(todo.shortfall) }), hint: t('ui.shell.todo.shortfallHint'), href: '/finance/accounts' }] : []),
    ...(todo.recurring ? [{ id: 'recurring', icon: CalendarClock, title: t('ui.shell.todo.recurring', { count: todo.recurring }), hint: t('ui.shell.todo.recurringHint'), href: '/finance/recurring' }] : []),
    ...(todo.invoices ? [{ id: 'invoices', icon: ReceiptText, title: t('ui.shell.todo.invoices', { count: todo.invoices }), hint: t('ui.shell.todo.invoicesHint'), href: '/finance/invoices' }] : []),
  ];

  return (
    <Dialog open={open} onOpenChange={next => { if (!next) onClose(); }}>
      <DialogContent className="shell-todo ui-rise">
        <DialogTitle className="shell-panel-title">{t('ui.shell.todo.title')}</DialogTitle>
        {items.length > 0 ? (
          <ul>
            {items.map(({ id, icon: Icon, title, hint, href }) => (
              <li key={id}>
                <Link href={href} className="todo-row" data-todo={id} onClick={onClose}>
                  <Icon size={20} strokeWidth={1.75} aria-hidden="true" />
                  <span><b>{title}</b><small>{hint}</small></span>
                  <ChevronRight size={16} strokeWidth={1.75} aria-hidden="true" />
                </Link>
              </li>
            ))}
          </ul>
        ) : (
          <p className="todo-empty" role="status">{t(todo.loading ? 'ui.shell.todo.loading' : 'ui.shell.todo.empty')}</p>
        )}
        {todo.partial && (
          <div className="todo-partial" role="alert">
            <span>{t('ui.shell.todo.partial')}</span>
            <Button type="button" variant="outline" size="sm" onClick={todo.reload}>{t('asyncState.retry')}</Button>
          </div>
        )}
        <Link href="/settings/notifications" className="todo-settings" onClick={onClose}>
          <Settings size={18} strokeWidth={1.75} aria-hidden="true" />{t('ui.shell.todo.settings')}
        </Link>
      </DialogContent>
    </Dialog>
  );
}
