'use client';

import { CalendarClock, ChevronDown, Mail, ReceiptText, Tag, TrendingDown, WifiOff } from 'lucide-react';
import Link from 'next/link';
import { useState, type ComponentType, type SVGProps } from 'react';
import { useInvites } from '@/components/features/ledgers/invites/InvitesProvider';
import { HOME_TODO, INVITED_PATH } from '@/components/features/ledgers/invites/model';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Card } from '@/components/ui/Card';
import { isNetworkError } from '@/lib/clientApi';
import { partsInTz } from '@/lib/userTime';
import type { HomeData } from '@/types/api';
import { shortDate } from './format';
import { monthRange, transactionsHref } from './links';

const ROW = 'flex min-h-13 items-center gap-x-3 px-4 py-0.5 tablet:px-5 desktop:px-6';
/** 圖示右邊：一行放不下時，按鈕換到文字下面。 */
const BODY = 'flex min-w-0 flex-1 flex-wrap items-center gap-x-3';
const LINK = 'type-body -me-2 ms-auto inline-flex min-h-12 items-center rounded-tag px-2 font-semibold text-accent-text hover:underline hover:underline-offset-4';

interface TodoItem { id: string; icon: ComponentType<SVGProps<SVGSVGElement>>; text: string; href: string; action: string; /** 不是出了問題，圖示用一般的顏色。 */ calm?: boolean }

/** 有事才出現的一行。最急的寫出來，其他的收在「還有幾件」裡。expanded 是上面已經有一張展開的邀請。 */
export function Todo({ home, expanded }: { home: HomeData; expanded: boolean }) {
  const { t } = useT();
  const { readOnly } = useActiveLedger();
  const [open, setOpen] = useState(false);
  const { list: invites, unverified, laterAt } = useInvites();
  const { shortfall, recurring, invoices, uncategorized } = home.todo;
  const items: TodoItem[] = [];
  if (shortfall) items.push({ id: 'shortfall', icon: TrendingDown, text: t('ui.shell.todo.shortfall', { date: shortDate(shortfall.date) }), href: '/finance/accounts', action: t('ui.home.todo.look') });
  // 邀請和目前選哪本帳無關，只能看的人也要看得到。
  if (!expanded && (invites.length || unverified)) {
    const text = invites.length > 1 ? t('ui.shell.todo.invites', { count: invites.length }) : invites.length ? t('ui.home.todo.invite', { ledger: invites[0].ledgerName }) : t('ui.ledgers.join.unverifiedTitle');
    items.push({ id: 'invites', icon: Mail, text, href: INVITED_PATH, action: t('ui.ledgers.join.look'), calm: true });
  }
  // 檢視者不能改，叫他去處理沒有用。
  if (!readOnly) {
    if (recurring) items.push({ id: 'recurring', icon: CalendarClock, text: t('ui.shell.todo.recurring', { count: recurring }), href: '/finance/recurring', action: t('ui.home.todo.fix') });
    if (invoices) items.push({ id: 'invoices', icon: ReceiptText, text: t('ui.shell.todo.invoices', { count: invoices }), href: '/finance/invoices', action: t('ui.home.todo.confirm') });
    if (uncategorized) items.push({ id: 'uncategorized', icon: Tag, text: t('ui.home.todo.uncategorized', { count: uncategorized }), href: transactionsHref(monthRange(home.yearMonth), undefined, null), action: t('ui.home.todo.sort') });
  }
  if (!items.length) return null;
  const rest = items.length - 1;
  return (
    <Card id={HOME_TODO} tabIndex={-1} padded={false} aria-label={t('ui.shell.todo.title')} data-home-todo="" data-move="home:todo">
      <ul className="divide-y divide-line">
        {(open ? items : items.slice(0, 1)).map(({ id, icon: Icon, text, href, action, calm }, i) => (
          // 剛從卡片收下來的那一列亮一下，看得出去了哪裡。
          <li key={id} className={ROW} data-move={`todo:${id}`} data-version={id === 'invites' && laterAt ? laterAt : undefined}>
            <Icon aria-hidden="true" strokeWidth={1.75} className={`size-[1.375rem] shrink-0 ${calm ? 'text-text2' : 'text-warn'}`} />
            <span className={BODY}>
              <span className="flex min-w-0 flex-1 basis-[8rem] flex-wrap items-center justify-between gap-x-3">
                {/* 開頭的「左半格是空的，往外凸半格才對得齊。 */}
                <span className={`type-row min-w-0 py-1.5 [overflow-wrap:anywhere] ${text.startsWith('「') ? '-indent-[0.5em]' : ''}`}>{text}</span>
                {i === 0 && rest > 0 && (
                  <button type="button" aria-expanded={open} onClick={() => setOpen(!open)} className="type-sub -mx-2 -my-1.5 inline-flex min-h-12 items-center gap-1 rounded-tag px-2 text-text2">
                    {t(open ? 'ui.home.todo.less' : 'ui.home.todo.more', { count: rest })}<ChevronDown aria-hidden="true" className={`size-4 ${open ? 'rotate-180' : ''}`} />
                  </button>
                )}
              </span>
              <Link href={href} aria-label={`${action}：${text}`} className={LINK}>{action}</Link>
            </span>
          </li>
        ))}
      </ul>
    </Card>
  );
}

/** 畫面是之前的內容時，寫清楚是什麼時候的。 */
export function Stale({ error, at, timezone, onRetry }: { error: unknown; at: number; timezone: string; onRetry: () => void }) {
  const { t } = useT();
  const time = clock(at, timezone);
  return (
    <Card padded={false} role="status" data-home-stale="" data-move="home:stale">
      <div className={ROW}>
        <WifiOff aria-hidden="true" strokeWidth={1.75} className="size-[1.375rem] shrink-0 text-warn" />
        <span className={BODY}>
          <span className="type-body min-w-0 flex-1 basis-[8rem] py-2">{t(isNetworkError(error) ? 'ui.home.stale.offline' : 'ui.home.stale.failed', { time })}</span>
          <button type="button" onClick={onRetry} className={LINK}>{t('ui.core.tryAgain')}</button>
        </span>
      </div>
    </Card>
  );
}

/** 帳本時區的時間：今天寫 14:32，更早的加上日期。 */
export function clock(at: number, timezone: string) {
  const then = partsInTz(timezone, at), now = partsInTz(timezone, null);
  const time = `${String(then.hour).padStart(2, '0')}:${String(then.minute).padStart(2, '0')}`;
  return then.day === now.day && then.month === now.month ? time : `${then.month}/${then.day} ${time}`;
}
