'use client';

import { CircleAlert, Plus, Webhook as WebhookIcon } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import Disclosure from '@/components/ui/Disclosure';
import { EmptyState } from '@/components/ui/EmptyState';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { ApiResponseError, notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi } from '@/lib/saveOnce';
import { useHomeData } from '../../home/useHomeData';
import { Notice } from '../../plan/parts';
import { ConfirmDialog, type Confirmation } from './ConfirmDialog';
import { useWhen } from './format';
import { Glyph } from './Glyph';
import { SecretDialog, type Secret } from './SecretDialog';
import { WebhookForm } from './WebhookForm';
import { WebhookSheet } from './WebhookSheet';

export interface Subscription { id: string; url: string; events: string[]; active: boolean; secretPrefix: string; createdAt: string; lastSuccessAt: string | null; lastFailureAt: string | null }

export const HOOKS_URL = '/api/user/webhooks';
/** 清單只寫網域和路徑，前面的 https:// 每個都一樣。 */
export const shortUrl = (url: string) => url.replace(/^https:\/\//, '').replace(/\/$/, '');
/** 最近一次是沒送到。 */
const failing = ({ lastSuccessAt, lastFailureAt }: Subscription) => Boolean(lastFailureAt && (!lastSuccessAt || lastFailureAt > lastSuccessAt));

export function Webhooks() {
  const { t } = useT();
  const when = useWhen();
  const list = useHomeData<{ subscriptions: Subscription[] | null }>(HOOKS_URL);
  const [form, setForm] = useState<{ key: number; open: boolean; item: Subscription | null } | null>(null);
  const [opened, setOpened] = useState('');
  const [secret, setSecret] = useState<Secret | null>(null);
  const [confirm, setConfirm] = useState<Confirmation | null>(null);
  const all = list.data?.subscriptions ?? [];

  const status = (item: Subscription) => {
    if (failing(item)) return t('ui.api.hook.bad', { time: when(item.lastFailureAt!) });
    return item.lastSuccessAt ? t('ui.api.hook.ok', { time: when(item.lastSuccessAt) }) : t('ui.api.hook.never');
  };
  const openForm = (item: Subscription | null) => { setOpened(''); setForm({ key: Date.now(), open: true, item }); };
  const askDelete = (item: Subscription) => {
    setOpened('');
    setConfirm({
      title: t('ui.api.hook.delTitle'), name: shortUrl(item.url), detail: status(item), action: t('ui.plan.delete'), effects: [t('ui.api.hook.delEffect'), t('ui.api.hook.delLog')],
      work: () => ledgerApi('').send('DELETE', `${HOOKS_URL}/${encodeURIComponent(item.id)}`).catch((error: unknown) => { if (!(error instanceof ApiResponseError && error.status === 404)) throw error; }),
      done: t('ui.api.hook.delDone'), onDone: () => notifyDataChanged('webhooks'), focusAfter: 'webhooks',
    });
  };

  const add = <Button type="button" variant="outline" onClick={() => openForm(null)}><Plus aria-hidden="true" />{t('ui.api.hook.add')}</Button>;
  const content = () => {
    if (!list.data) return list.error ? <ErrorState error={list.error} onRetry={list.reload} className="px-0 py-4" /> : <SkeletonRows count={2} />;
    return (
      <>
        {Boolean(list.error) && <Notice className="mx-(--pad) mb-3" action={<Button type="button" variant="outline" size="sm" onClick={list.reload}>{t('ui.core.tryAgain')}</Button>}>{t('ui.tags.stats.failed')}</Notice>}
        {all.length ? (
          <ul className="plan-rows">
            {all.map((item) => (
              <li key={item.id}>
                <Row
                  icon={<Glyph icon={WebhookIcon} />} title={<span className={item.active ? undefined : 'text-text2'}>{shortUrl(item.url)}</span>} onClick={() => setOpened(item.id)}
                  detail={(
                    <>
                      {!item.active && <>{t('ui.api.hook.off')}・</>}
                      {failing(item) ? <span className="inline-flex items-center gap-1 font-medium text-danger"><CircleAlert aria-hidden="true" className="size-4 shrink-0" />{status(item)}</span> : status(item)}
                    </>
                  )}
                />
              </li>
            ))}
          </ul>
        ) : <EmptyState compact title={t('ui.api.hook.empty')} action={add} />}
      </>
    );
  };

  return (
    <Card padded={false} aria-labelledby="webhooks" className="connect-card">
      <CardHeader id="webhooks" title={t('ui.api.hook.title')} action={all.length > 0 ? add : undefined} className="px-(--pad) pt-4 pb-1 tablet:pt-5" />
      <p className="type-body px-(--pad) pb-2 text-pretty text-text2">{t('ui.api.hook.intro')}</p>
      {content()}
      <Disclosure title={t('ui.api.hook.how')} className="mx-(--pad) mb-4"><Signature /></Disclosure>
      <WebhookSheet item={all.find(({ id }) => id === opened) ?? null} onClose={() => setOpened('')} onEdit={openForm} onDelete={askDelete} />
      {form && (
        <WebhookForm
          key={form.key} open={form.open} item={form.item} onClose={() => setForm((now) => now && { ...now, open: false })}
          onCreated={(value) => setSecret({ title: t('ui.api.hook.once'), warning: t('ui.api.hook.onceHint'), label: t('ui.api.hook.secret'), value, focusAfter: 'webhooks' })}
        />
      )}
      <SecretDialog secret={secret} onClose={() => setSecret(null)}><Disclosure title={t('ui.api.hook.how')}><Signature /></Disclosure></SecretDialog>
      <ConfirmDialog item={confirm} onClose={() => setConfirm(null)} />
    </Card>
  );
}

/** 標頭的格式固定，不翻譯。 */
function Signature() {
  const { t } = useT();
  return (
    <div className="type-body space-y-2 text-text2">
      <p>{t('ui.api.hook.how1')}</p>
      <code className="block rounded-control bg-surface2 px-3 py-2 font-mono text-sm text-text [overflow-wrap:anywhere] forced-colors:border">X-AssetPilot-Signature: t=&lt;unix 秒&gt;,v1=&lt;HMAC-SHA256 hex&gt;</code>
      <p>{t('ui.api.hook.how2')}</p>
      <p>{t('ui.api.hook.how3')}</p>
    </div>
  );
}
