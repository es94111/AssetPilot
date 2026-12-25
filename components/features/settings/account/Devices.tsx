'use client';

import { RefreshCw } from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { ApiResponseError } from '@/lib/clientApi';
import { localeTag } from '@/lib/i18n/localeTag';
import type { useHomeData } from '../../home/useHomeData';
import { Notice } from '../../plan/parts';
import { send } from '../shared/act';
import type { Confirmation } from '../shared/Confirm';
import { Group } from '../shared/list';
import { useWhen } from '../shared/when';
import { countryName, methodName, type Login, type Session } from './logins';

/** 一次先看幾筆，不然二十台裝置會把下面的東西推得很遠。 */
const FIRST = 4;

type Feed<T> = ReturnType<typeof useHomeData<T>>;

/** 清單的共同部分：重新讀取、讀不到、先看幾筆。 */
function FeedGroup<Item>({ id, title, hint, feed, items, none, unread, all, children }: {
  id: string; title: string; hint: string; feed: Feed<unknown>; items: Item[] | null; none?: string; unread: string; all: (count: number) => string; children: (item: Item) => ReactNode;
}) {
  const { t } = useT();
  const [open, setOpen] = useState(false);
  const more = (items?.length ?? 0) > FIRST;
  return (
    <Group
      id={id} title={title} hint={items?.length ? hint : undefined}
      action={<IconButton label={`${t('ui.settings.reload')}：${title}`} icon={<RefreshCw strokeWidth={1.75} className={feed.loading && items ? 'animate-spin' : undefined} />} className="-my-2.5 -me-2.5" onClick={feed.reload} />}
      foot={(more || !items || !items.length) && (
        !items && feed.error ? <Notice role="alert" action={<Button type="button" variant="outline" size="sm" onClick={feed.reload}>{t('ui.core.tryAgain')}</Button>}>{unread}</Notice>
          : !items ? <SkeletonRows count={2} />
            : !items.length ? <p className="type-body text-text2">{none}</p>
              : <Button type="button" variant="ghost" className="-ms-4 justify-self-start text-accent-text" aria-expanded={open} onClick={() => setOpen(!open)}>{open ? t('ui.settings.showLess') : all(items!.length)}</Button>
      )}
    >
      {items?.length ? (open ? items : items.slice(0, FIRST)).map(children) : undefined}
    </Group>
  );
}

/** 登入中的裝置。這一台排最前面，用「登出」離開；其他的可以從這裡登出。 */
export function Sessions({ feed, onConfirm }: { feed: Feed<{ sessions?: Session[] | null }>; onConfirm: (item: Confirmation) => void }) {
  const { t } = useT();
  const ts = (key: string, vars?: Record<string, string | number>) => t(`ui.settings.sessions.${key}`, vars);
  const { when } = useWhen();
  const items = feed.data ? [...(feed.data.sessions ?? [])].sort((a, b) => Number(b.isCurrent) - Number(a.isCurrent) || b.loginAt - a.loginAt) : null;
  const end = (session: Session, name: string, detail: string) => onConfirm({
    title: ts('endTitle'), name, detail, action: ts('end'), danger: true, effects: [ts('effectNow'), ts('effectUnsent'), ts('effectMethod')],
    run: () => send('DELETE', `/api/account/sessions/${encodeURIComponent(session.id)}`).catch((reason) => { if (!(reason instanceof ApiResponseError && reason.status === 404)) throw reason; }),
    done: ts('done', { name }), onDone: feed.reload, onUnsure: feed.reload, focusAfter: 'sessions',
  });
  return (
    <FeedGroup id="sessions" title={ts('title')} hint={ts('hint')} feed={feed} items={items} unread={ts('unread')} all={(count) => ts('all', { count })}>
      {(session) => {
        const name = session.deviceName || t('ui.settings.device.unknown');
        const detail = [ts('at', { when: when(Number(session.loginAt) || 0) }), session.ipAddress && session.ipAddress !== 'unknown' && ts('ip', { ip: session.ipAddress })].filter(Boolean).join('・');
        return (
          <li key={session.id}>
            <Row
              title={name} detail={detail}
              amount={session.isCurrent ? <span className="type-sub rounded-tag bg-accent-soft px-2 py-1 font-semibold text-accent-text forced-colors:border">{ts('here')}</span>
                : <Button type="button" variant="outline" size="sm" aria-label={ts('endName', { name })} onClick={() => end(session, name, detail)}>{ts('end')}</Button>}
            />
          </li>
        );
      }}
    </FeedGroup>
  );
}

/** 最近的登入。只有成功的，失敗的由管理員看。 */
export function Logins({ feed }: { feed: Feed<{ logs?: Login[] | null }> }) {
  const { t, locale } = useT();
  const tl = (key: string, vars?: Record<string, string | number>) => t(`ui.settings.logins.${key}`, vars);
  const { when } = useWhen();
  const items = feed.data ? feed.data.logs ?? [] : null;
  return (
    <FeedGroup id="logins" title={tl('title')} hint={tl('hint', { count: items?.length ?? 0 })} feed={feed} items={items} none={tl('none')} unread={tl('unread')} all={(count) => t('ui.settings.showAll', { count })}>
      {(login) => {
        const method = methodName(login.loginMethod);
        const place = [login.country === 'LOCAL' ? tl('local') : countryName(login.country, localeTag(locale)), login.ipAddress && login.ipAddress !== 'unknown' && t('ui.settings.sessions.ip', { ip: login.ipAddress }), login.isAdminLogin && tl('admin')].filter(Boolean).join('・');
        return (
          <li key={`${login.loginAt}-${login.deviceId}-${login.ipAddress}`}>
            <Row
              title={when(Number(login.loginAt) || 0)} detail={[login.device || t('ui.settings.device.unknown'), place].filter(Boolean).join('・')}
              amount={<span className="type-body font-normal text-text2">{tl('with', { method: method.key ? tl(method.key) : ` ${method.name}` })}</span>}
            />
          </li>
        );
      }}
    </FeedGroup>
  );
}
