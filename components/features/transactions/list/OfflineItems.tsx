'use client';

import { CloudUpload, TriangleAlert } from 'lucide-react';
import { useEffect, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useShell } from '@/components/layout/ShellContext';
import { Card, CardHeader } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { getActiveLedgerId } from '@/lib/clientApi';
import { getQueue, OFFLINE_QUEUE_EVENT } from '@/lib/clientOfflineQueue';
import type { OfflineQueueItem } from '@/lib/offlineQueueCore';
import { shortDate } from './filters';
import type { Meta } from './model';

/**
 * 離線時記的、還在這台裝置上的交易。伺服器還沒有，所以不混進清單，也不算進合計。
 * 伺服器拒絕的，按一下打開處理的面板（components/features/offline/UnsentSheet.tsx）。
 */
export default function OfflineItems({ meta, today }: { meta: Meta | null; today: string }) {
  const { t } = useT();
  const { setPanel } = useShell();
  const [items, setItems] = useState<OfflineQueueItem[]>([]);
  useEffect(() => {
    const read = () => setItems(getQueue().filter((item) => !item.ledgerId || item.ledgerId === getActiveLedgerId()));
    read();
    window.addEventListener(OFFLINE_QUEUE_EVENT, read);
    return () => window.removeEventListener(OFFLINE_QUEUE_EVENT, read);
  }, []);
  if (items.length === 0) return null;
  const name = (list: { id: string; name: string }[] | undefined, id: unknown) => list?.find((item) => item.id === id)?.name ?? '';
  return (
    <Card padded={false} className="mb-4">
      <CardHeader title={t('ui.tx.queue.title', { count: items.length })} className="px-4 pt-4 desktop:px-5" />
      <ul>
        {items.map(({ id, kind, status, payload, lastError }) => {
          const Icon = status === 'failed' ? TriangleAlert : CloudUpload;
          const type = kind === 'transfer' ? 'transfer' : payload.type === 'income' ? 'income' : 'expense';
          return (
            <li key={id}>
              <Row
                onClick={status === 'failed' ? () => setPanel('unsent') : undefined}
                icon={<span aria-hidden="true" className="grid size-10 shrink-0 place-items-center rounded-control bg-warn-soft text-warn"><Icon strokeWidth={1.75} className="size-5" /></span>}
                title={String(payload.note || '') || name(meta?.categories, payload.categoryId) || t(`ui.tx.type.${type}`)}
                detail={status === 'failed' ? t('ui.tx.queue.failed', { reason: lastError || '' }) : `${shortDate(String(payload.date), today)} · ${t('ui.tx.queue.waiting')}`}
                amount={<Money value={Number(payload.amount)} currency={String(payload.currency || 'TWD')} kind={type} />}
              />
            </li>
          );
        })}
      </ul>
    </Card>
  );
}
