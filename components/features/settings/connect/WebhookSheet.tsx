'use client';

import { CircleAlert, CircleCheck, Clock, RefreshCw } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Sheet } from '@/components/ui/Sheet';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { Switch } from '@/components/ui/Switch';
import { webhookEventLabelKey } from '@/lib/apiIntegrationUi';
import { notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi } from '@/lib/saveOnce';
import { useHomeData } from '../../home/useHomeData';
import { Failure, Notice, useLast } from '../../plan/parts';
import { useSubmit } from '../../plan/useSubmit';
import { useWhen } from './format';
import { reasonOf } from './reason';
import { HOOKS_URL, shortUrl, type Subscription } from './Webhooks';

interface Delivery { id: string; eventType: string; status: string; attempts: number; lastStatusCode: number | null; lastError: string; createdAt: string; updatedAt: string; deliveredAt: string | null }
interface Props { item: Subscription | null; onClose: () => void; onEdit: (item: Subscription) => void; onDelete: (item: Subscription) => void }

/** 一個 Webhook：開關、通知什麼、最近送出的結果與沒送到的原因。 */
export function WebhookSheet(props: Props) {
  const shown = useLast(props.item);
  return shown ? <Panel key={shown.id} {...props} shown={shown} /> : null;
}

function Panel({ item, shown, onClose, onEdit, onDelete }: Props & { shown: Subscription }) {
  const { t } = useT();
  const { busy, failure, run } = useSubmit();
  const [wanted, setWanted] = useState<boolean | null>(null);
  // 清單重讀之後就照新的顯示，別處剛改的才看得到。正在送出時讀到的可能是舊的，先不換。
  const sending = useRef(busy);
  useEffect(() => { sending.current = busy; });
  useEffect(() => { if (!sending.current) setWanted(null); }, [shown]);
  const events = shown.events.map((event) => webhookEventLabelKey(event)).filter((key) => key !== null).map((key) => t(key)).join('、');
  const toggle = async (active: boolean) => {
    setWanted(active);
    const done = await run(() => ledgerApi('').send('PATCH', `${HOOKS_URL}/${encodeURIComponent(shown.id)}`, { active }));
    // 成功時留著選好的樣子，等清單更新；沒成功就回到清單上的樣子。
    if (!done) setWanted(null);
    notifyDataChanged('webhooks');
  };
  return (
    <Sheet
      open={item !== null} onOpenChange={(open) => { if (!open && !busy) onClose(); }} title={<span className="[overflow-wrap:anywhere]">{shortUrl(shown.url)}</span>} description={events}
      footer={(
        <>
          <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={busy} onClick={() => onDelete(shown)}>{t('ui.plan.delete')}</Button>
          <Button type="button" variant="outline" disabled={busy} onClick={() => onEdit(shown)}>{t('ui.plan.edit')}</Button>
        </>
      )}
    >
      <div className="space-y-6">
        <div>
          <Switch label={t('ui.api.hook.on')} hint={t('ui.api.hook.onHint')} checked={wanted ?? shown.active} disabled={busy} onChange={toggle} />
          <Failure text={failure} className="mt-2" />
        </div>
        <Deliveries id={item?.id ?? null} />
      </div>
    </Sheet>
  );
}

function Deliveries({ id }: { id: string | null }) {
  const { t } = useT();
  const when = useWhen();
  const list = useHomeData<{ deliveries: Delivery[] | null }>(id && `${HOOKS_URL}/deliveries?subscriptionId=${encodeURIComponent(id)}&limit=20`);
  const rows = useLast(list.data)?.deliveries ?? null;
  const loaded = list.data !== null || rows !== null;
  return (
    <section aria-labelledby="hook-recent">
      <div className="flex flex-wrap items-center justify-between gap-x-3">
        <h3 id="hook-recent" className="type-section">{t('ui.api.hook.recent')}</h3>
        <Button type="button" variant="ghost" size="sm" className="-me-3" loading={list.loading && loaded} onClick={list.reload}><RefreshCw aria-hidden="true" strokeWidth={1.75} />{t('ui.api.hook.refresh')}</Button>
      </div>
      {!loaded ? (list.error ? <ErrorState error={list.error} onRetry={list.reload} className="px-0 py-4" /> : <SkeletonRows count={3} />) : (
        <>
          {Boolean(list.error) && <Notice role="status" className="my-2">{t('ui.tags.stats.failed')}</Notice>}
          {!rows?.length ? <p className="type-body py-2 text-text2">{t('ui.api.hook.none')}</p> : (
            <>
              <p className="type-sub pb-1 text-text2">{t('ui.api.hook.retry')}</p>
              <ul className="divide-y divide-line">{rows.map((row) => <li key={row.id} className="py-3"><Result row={row} time={when(row.deliveredAt ?? row.updatedAt ?? row.createdAt)} /></li>)}</ul>
            </>
          )}
        </>
      )}
    </section>
  );
}

function Result({ row, time }: { row: Delivery; time: string }) {
  const { t } = useT();
  const tried = row.attempts > 0, wrong = row.status !== 'success' && (tried || Boolean(row.lastError));
  const event = webhookEventLabelKey(row.eventType);
  const [Icon, color, word] = row.status === 'success' ? [CircleCheck, 'text-text2', 'ui.api.hook.sent'] as const
    : row.status === 'failed' ? [CircleAlert, 'text-danger', 'ui.api.hook.failed'] as const : [Clock, wrong ? 'text-warn' : 'text-text2', wrong ? 'ui.api.hook.waiting' : 'ui.api.hook.queued'] as const;
  const code = row.lastStatusCode ? `HTTP ${row.lastStatusCode}` : '';
  return (
    <div className="flex gap-2.5">
      <Icon aria-hidden="true" strokeWidth={1.75} className={`mt-0.5 size-5 shrink-0 ${color}`} />
      <div className="min-w-0 flex-1 [overflow-wrap:anywhere]">
        <p className="flex flex-wrap items-baseline justify-between gap-x-3"><b className={`type-body font-semibold ${row.status === 'failed' ? 'text-danger' : ''}`}>{t(word)}</b><span className="type-sub text-text2">{time}</span></p>
        <p className="type-sub text-text2">{[event && t(event), row.attempts > 1 && t('ui.api.hook.tries', { count: row.attempts }), row.status === 'success' && code].filter(Boolean).join('・')}</p>
        {wrong && <p className="type-body mt-0.5">{t(`ui.api.hook.why.${reasonOf(row.lastStatusCode, row.lastError)}`, { code })}</p>}
        {/* 寫程式的人需要原本的訊息才查得到問題。只有狀態碼的上面已經寫了。 */}
        {wrong && row.lastError && !/^HTTP \d+$/.test(row.lastError) && <p className="type-sub mt-0.5 font-mono text-text2">{row.lastError}</p>}
      </div>
    </div>
  );
}
