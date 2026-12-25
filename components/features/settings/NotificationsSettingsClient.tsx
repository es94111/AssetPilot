'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useHold } from '@/hooks/useHold';
import { useHomeData } from '../home/useHomeData';
import '../plan/plan.css';
import { PushDevices, PushKinds, type Preferences } from './notifications/PushDevices';
import { usePush } from './notifications/push';
import { ReportMail } from './notifications/ReportMail';
import type { ReportSchedule } from './notifications/reports';
import { ThisDevice } from './notifications/ThisDevice';
import { ConfirmDialog, type Confirmation } from './shared/Confirm';
import { Columns } from './shared/list';

/** 通知：先說這台裝置收不收得到，再選要通知哪些、報表什麼時候寄。 */
export default function NotificationsSettingsClient() {
  const { t } = useT();
  const push = usePush();
  const kinds = useHomeData<{ preferences?: Preferences }>(push.state === 'closed' ? null : '/api/push/preferences');
  const mail = useHomeData<ReportSchedule[]>('/api/user/report-schedules');
  // 每一塊的高度讀到才知道，到齊再一起出現，下面的才不會往下掉。
  const hold = useHold(push.state === 'loading' || (push.state !== 'closed' && !kinds.data && !kinds.error) || (!mail.data && !mail.error));
  const [confirmation, setConfirmation] = useState<Confirmation | null>(null);
  return (
    <>
      <PageHeader title={t('ui.shell.nav.settings')} />
      {hold ? (
        <Loading>
          <Columns wide="both">
            <div className="plan-stack"><Skeleton className="h-40 w-full rounded-card" /><Skeleton className="h-80 w-full rounded-card" /></div>
            <div className="plan-stack"><Skeleton className="h-32 w-full rounded-card" /><Skeleton className="h-52 w-full rounded-card" /></div>
          </Columns>
        </Loading>
      ) : <Columns wide="both" data-settings="notifications">
        <div className="plan-stack">
          <ThisDevice push={push} />
          {push.state !== 'closed' && <PushKinds feed={kinds} />}
        </div>
        <div className="plan-stack">
          {push.state !== 'closed' && <PushDevices push={push} onConfirm={setConfirmation} />}
          <ReportMail feed={mail} onConfirm={setConfirmation} />
        </div>
      </Columns>}
      <ConfirmDialog item={confirmation} onClose={() => setConfirmation(null)} />
    </>
  );
}
