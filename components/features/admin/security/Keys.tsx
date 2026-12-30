'use client';

import { useEffect, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Presence } from '@/components/ui/Presence';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError } from '@/lib/clientApi';
import type { SectionProps } from '../AdminClient';
import { send, useAction } from '../api';
import { activeRotation, API, PURPOSES, type KeyStatus, type Purpose } from '../data';
import { ConfirmDialog, Failure, HowTo, Loaded, Note, Panel, Values } from '../parts';
import { useAdminTime } from '../time';
import { useFresh } from '../useFresh';
import { STEPS, stepOf } from './keyPlan';
import { KeySettings } from './KeySettings';

/** 伺服器的代碼換成白話。沒有對應的寫出代碼，方便查紀錄。 */
export function useKeyWords() {
  const { t } = useT();
  const word = (code: string) => { const path = `ui.admin.keys.codes.${code}`, text = t(path); return text === path ? t('ui.admin.keys.codes.other', { code }) : text; };
  return {
    word,
    /** 這一支的錯誤說明是英文，依代碼換掉。 */
    explain: (error: unknown) => (error instanceof ApiResponseError && /^[A-Z_]+$/.test(error.code) ? new Error(word(error.code)) : error),
  };
}

/** 三種金鑰目前的狀態、輪替停在哪一步，以及自動輪替的設定。每 30 秒更新。 */
export function KeysSection({ canWrite }: SectionProps) {
  const { t } = useT();
  const { word } = useKeyWords();
  const status = useFresh<KeyStatus>(API.keys);
  const { reload } = status;
  useEffect(() => { const timer = window.setInterval(reload, 30_000); return () => window.clearInterval(timer); }, [reload]);
  return (
    <>
      <Panel title={t('ui.admin.keys.now')} hint={t('ui.admin.keys.nowHint')}>
        <Loaded from={status} lines={5}>
          {(data) => (
            <>
              {!data.keyringEnabled && (
                <Note tone={data.keyringErrorCode ? 'bad' : 'info'}>{data.keyringErrorCode ? word(data.keyringErrorCode) : t('ui.admin.keys.off')}</Note>
              )}
              {(data.keyringEnabled || !!data.keyringErrorCode) && <ul>{PURPOSES.map((purpose) => <li key={purpose} className="border-t border-line py-4 first:border-t-0 first:pt-0 last:pb-0"><KeyRow purpose={purpose} data={data} canWrite={canWrite} reload={reload} /></li>)}</ul>}
              {!data.keyringEnabled && canWrite && <HowTo names={['KEYRING_ROOT_KEK', 'KEYRING_ENABLE']}>{t('ui.admin.keys.howTo')}</HowTo>}
            </>
          )}
        </Loaded>
      </Panel>
      {/* 沒有啟用時，副本和排程都沒有意義，只留上面的說明。 */}
      {!!status.data && (status.data.keyringEnabled || !!status.data.keyringErrorCode) && (
        <>
          <Panel title={t('ui.admin.keys.replicas')} hint={t('ui.admin.keys.replicasHint')}><Replicas data={status.data} /></Panel>
          {canWrite && <KeySettings status={status} />}
        </>
      )}
    </>
  );
}

function KeyRow({ purpose, data, canWrite, reload }: { purpose: Purpose; data: KeyStatus; canWrite: boolean; reload: () => void }) {
  const { t } = useT();
  const { date, when } = useAdminTime();
  const { word, explain } = useKeyWords();
  const show = useToast();
  const { busy, failure, run, clear } = useAction(reload);
  const [asking, setAsking] = useState(false);
  const schedule = data.schedules.find((item) => item.purpose === purpose);
  const key = data.activeKeys.find((item) => item.purpose === purpose && item.status === 'active');
  const rotation = activeRotation(data, purpose);
  const ready = rotation && data.readiness.find((item) => item.rotationId === rotation.id);
  const name = t(`ui.admin.keys.purpose.${purpose}`);
  const code = [rotation?.lastErrorCode, schedule?.lastErrorCode].find((item) => item && item !== 'ADMIN_PAUSED');
  const stopped = !!schedule?.paused || rotation?.status === 'paused';
  const toggle = () => run('toggle', async () => {
    await send('POST', API.keys, { purpose, action: stopped ? 'resume' : 'pause' }).catch((error) => { throw explain(error); });
    setAsking(false);
    show(t(stopped ? 'ui.admin.keys.resumed' : 'ui.admin.keys.pausedDone', { name }), 'success');
  });
  const plan = schedule?.enabled ? t(schedule.paused ? 'ui.admin.keys.planPaused' : 'ui.admin.keys.plan', { days: schedule.intervalDays, date: date(schedule.nextRunAt) }) : t('ui.admin.keys.noPlan');
  const at = rotation ? stepOf(rotation, !ready) : -1;
  return (
    <div className="grid gap-3" role="group" aria-label={name}>
      <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-2">
        <div className="min-w-0 flex-1 basis-60">
          <h4 className="type-row font-semibold">{name}</h4>
          <p className="type-sub text-text2">{t(`ui.admin.keys.about.${purpose}`)}</p>
          <p className="type-body mt-1">{plan}</p>
          <p className="type-sub text-text2 [overflow-wrap:anywhere]">{key ? t('ui.admin.keys.current', { kid: key.kid, date: date(key.createdAt) }) : t('ui.admin.keys.noKey')}</p>
        </div>
        {canWrite && (schedule?.enabled || rotation) && (
          <Button type="button" variant={stopped ? 'secondary' : 'outline'} loading={!!busy} aria-label={`${t(stopped ? 'ui.recurring.resume' : 'ui.recurring.pause')}：${name}`} onClick={() => { clear(); if (stopped) void toggle(); else setAsking(true); }}>{t(stopped ? 'ui.recurring.resume' : 'ui.recurring.pause')}</Button>
        )}
      </div>
      {rotation && (
        <div className="grid gap-2">
          <ol className="ad-steps" aria-label={t('ui.admin.keys.steps', { name })}>
            {STEPS.map((step, index) => {
              const state = index < at ? 'done' : index === at ? (stopped || code ? 'stuck' : 'now') : 'next';
              return <li key={step} data-state={state} aria-current={index === at ? 'step' : undefined}>{t(`ui.admin.keys.step.${step}`)}{state === 'done' && <span className="sr-only">{t('ui.admin.keys.stepDone')}</span>}</li>;
            })}
          </ol>
          <p className="type-body text-text2" role="status">
            {t(stopped ? (at === 1 ? 'ui.admin.keys.stoppedEarly' : 'ui.admin.keys.stopped') : at === 1 ? 'ui.admin.keys.waiting' : 'ui.admin.keys.working', {
              count: rotation.reencrypted.toLocaleString('zh-TW'), ready: ready?.readyCount ?? 0, expected: Math.max(ready?.expectedCount ?? data.expectedInstanceCount, ready?.observedCount ?? 0), time: when(rotation.updatedAt),
            })}
            {!!ready?.failedCount && ` ${t('ui.admin.keys.readyFailed', { count: ready.failedCount })}`}
          </p>
        </div>
      )}
      {code && <Note tone="bad">{word(code)}{!!schedule?.lastErrorAt && `（${when(schedule.lastErrorAt)}）`}</Note>}
      {!asking && <Failure failure={failure?.text} />}
      <Presence>{asking && (
        <ConfirmDialog
          title={t('ui.admin.keys.pauseAsk', { name })} description={t('ui.admin.keys.pauseHint')} effects={[t(rotation ? 'ui.admin.keys.pauseBatch' : 'ui.admin.keys.pausePlan'), t('ui.admin.keys.pauseSafe')]} danger={false}
          action={t('ui.recurring.pause')} busy={!!busy} failure={failure?.text} onClose={() => setAsking(false)} onConfirm={toggle}
        />
      )}</Presence>
    </div>
  );
}

function Replicas({ data }: { data: KeyStatus }) {
  const { t } = useT();
  const { when } = useAdminTime();
  const few = data.freshInstanceCount < data.expectedInstanceCount;
  return (
    <>
      {few && <Note tone="warn">{t('ui.admin.keys.few', { online: data.freshInstanceCount, expected: data.expectedInstanceCount })}</Note>}
      <Values items={[
        { label: t('ui.admin.keys.online'), value: t('ui.admin.keys.onlineOf', { online: data.freshInstanceCount, expected: data.expectedInstanceCount }) },
        ...data.instances.map((item) => ({
          label: t('ui.admin.keys.replica', { id: item.id }), value: t(!item.online ? 'ui.admin.keys.lost' : item.keyringEnabled ? 'ui.admin.keys.ready' : 'ui.admin.keys.notReady'), note: t('ui.admin.keys.seen', { time: when(item.lastSeenAt) }),
        })),
        { label: t('ui.admin.keys.backup'), value: data.backupConfirmedAt ? t('ui.admin.keys.backupDone', { time: when(data.backupConfirmedAt) }) : t('ui.admin.keys.backupNot') },
      ]} />
    </>
  );
}
