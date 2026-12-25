'use client';

import { RefreshCw } from 'lucide-react';
import { useState } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { useToast } from '@/components/ui/Toast';
import type { SectionProps } from '../AdminClient';
import { send, useAction } from '../api';
import { API, type ServerTime } from '../data';
import { CLOCK_LIMIT, OFFSET_LIMIT } from '../overview/attention';
import { Failure, HowTo, Loaded, Note, Panel, Values } from '../parts';
import { useAdminTime } from '../time';

/** 伺服器的時鐘準不準。這裡只能量出差多少，要改時鐘得到主機上設定。 */
export function TimeSection({ canWrite }: SectionProps) {
  const { t } = useT();
  const { exact, span } = useAdminTime();
  const show = useToast();
  const time = useHomeData<ServerTime>(API.time);
  const { busy, failure, run } = useAction(time.reload);
  const [checked, setChecked] = useState<{ offsetMs: number; host: string } | null>(null);
  const compare = () => run('sync', async () => { setChecked(null); setChecked(await send('POST', '/api/admin/server-time/ntp-sync', undefined, 0)); });
  const reset = () => run('reset', async () => {
    await send('PUT', API.time, { mode: 'reset' });
    setChecked(null);
    show(t('ui.admin.clock.cleared'), 'success');
  });
  const drift = (ms: number) => (Math.abs(ms) < 1000 ? t('ui.admin.clock.exact') : t(ms > 0 ? 'ui.admin.clock.slow' : 'ui.admin.clock.fast', { gap: span(ms) }));
  return (
    <Panel title={t('ui.admin.clock.title')} hint={t('ui.admin.clock.hint')}>
      <Loaded from={time} lines={4}>
        {(data) => {
          const gap = data.realNow - (time.started + time.at) / 2, slack = (time.at - time.started) / 2, off = Math.abs(gap) - slack > CLOCK_LIMIT;
          return (
            <>
              {(off || Math.abs(data.offsetMs) >= OFFSET_LIMIT) && <Note tone="warn">{off ? t('ui.admin.clock.off', { gap: span(gap) }) : t('ui.admin.clock.offset')}</Note>}
              <Values items={[
                { label: t('ui.admin.clock.now'), value: exact(data.realNow), note: t('ui.admin.clock.readAt') },
                { label: t('ui.admin.clock.device'), value: Math.abs(gap) - slack < 1000 ? t('ui.admin.value.timeFine') : t(gap > 0 ? 'ui.admin.clock.ahead' : 'ui.admin.clock.behind', { gap: span(gap) }) },
                { label: t('ui.admin.clock.standard'), value: data.offsetMs ? drift(data.offsetMs) : t('ui.admin.clock.never') },
                { label: t('ui.admin.clock.zone'), value: data.timezone || 'UTC' }, { label: t('ui.admin.clock.up'), value: span(data.uptimeSeconds * 1000) },
              ]} />
              {canWrite && (
                <div className="flex flex-wrap gap-2">
                  <Button type="button" variant="outline" loading={busy === 'sync'} disabled={!!busy && busy !== 'sync'} onClick={compare}><RefreshCw aria-hidden="true" strokeWidth={1.75} />{t('ui.admin.clock.compare')}</Button>
                  {data.offsetMs !== 0 && <Button type="button" variant="ghost" loading={busy === 'reset'} disabled={!!busy && busy !== 'reset'} onClick={reset}>{t('ui.admin.clock.clear')}</Button>}
                </div>
              )}
              {checked && <Note tone={Math.abs(checked.offsetMs) >= OFFSET_LIMIT ? 'warn' : 'good'} role="status">{t('ui.admin.clock.result', { host: checked.host, result: drift(checked.offsetMs) })}</Note>}
              <Failure failure={failure?.text} />
              {canWrite && <HowTo title={t('ui.admin.clock.fix')}>{t('ui.admin.clock.howTo')}</HowTo>}
            </>
          );
        }}
      </Loaded>
    </Panel>
  );
}
