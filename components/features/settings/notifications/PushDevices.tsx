'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { ApiResponseError, isUncertain } from '@/lib/clientApi';
import type { useHomeData } from '../../home/useHomeData';
import { Notice } from '../../plan/parts';
import { send, useAct } from '../shared/act';
import type { Confirmation } from '../shared/Confirm';
import { readAgent } from '../shared/device';
import { Group, Setting, SwitchSetting } from '../shared/list';
import { useWhen } from '../shared/when';
import { StepUpError } from '../Reauth';
import { useToast } from '@/components/ui/Toast';
import { localPush, type usePush } from './push';
import type { PushDevice } from './pushState';

const KINDS = { bill_due: 'bill', budget_exceeded: 'budget', dividend: 'dividend', ledger: 'shared' } as const;
type Kind = keyof typeof KINDS;
export type Preferences = Record<Kind, boolean>;

/** 每一種通知各自的開關。伺服器沒有給的種類不列。 */
export function PushKinds({ feed }: { feed: ReturnType<typeof useHomeData<{ preferences?: Preferences }>> }) {
  const { t } = useT();
  const tn = (key: string, vars?: Record<string, string>) => t(`ui.settings.notify.${key}`, vars);
  const toast = useToast();
  const act = useAct(feed.reload);
  const [wanted, setWanted] = useState<Partial<Preferences>>({});
  const saved = feed.data?.preferences;
  const change = async (kind: Kind, next: boolean) => {
    setWanted({ [kind]: next });
    if (await act.run(() => send('PUT', '/api/push/preferences', { preferences: { [kind]: next } }))) {
      toast(tn(next ? 'kindOn' : 'kindOff', { name: tn(KINDS[kind]) }), 'success');
      feed.reload();
    } else setWanted({});
  };
  return (
    <Group
      id="push-kinds" title={tn('kinds')} hint={tn('kindsHint')}
      foot={!saved ? (feed.error
        ? <Notice role="alert" action={<Button type="button" variant="outline" size="sm" onClick={feed.reload}>{t('ui.core.tryAgain')}</Button>}>{tn('kindsUnread')}</Notice>
        : <SkeletonRows count={4} />) : act.error && <StepUpError flush error={act.error} />}
    >
      {saved && (Object.keys(KINDS) as Kind[]).filter((kind) => kind in saved).map((kind) => (
        <SwitchSetting key={kind} label={tn(KINDS[kind])} hint={tn(`${KINDS[kind]}Hint`)} checked={wanted[kind] ?? saved[kind]} disabled={act.busy} onChange={(next) => change(kind, next)} />
      ))}
    </Group>
  );
}

/** 一次先看幾台，最多可以有二十台。 */
const FIRST = 4;

/** 收通知的裝置與測試通知。 */
export function PushDevices({ push, onConfirm }: { push: ReturnType<typeof usePush>; onConfirm: (item: Confirmation) => void }) {
  const { t } = useT();
  const tn = (key: string, vars?: Record<string, string | number>) => t(`ui.settings.notify.${key}`, vars);
  const { when } = useWhen();
  const [sent, setSent] = useState('');
  const test = useAct(push.reload);
  const { devices, reload } = push;
  const [all, setAll] = useState(false);
  const sorted = [...(devices ?? [])].sort((a, b) => Number(b.isCurrent) - Number(a.isCurrent) || b.createdAt - a.createdAt);

  const nameOf = ({ userAgent }: PushDevice) => {
    const { system, browser } = readAgent(userAgent);
    if (system && browser) return `${system} · ${browser}`;
    return system || browser || t('ui.settings.device.unknown');
  };
  const sendTest = async () => {
    setSent('');
    let delivered = 0;
    const done = await test.run(async () => {
      try {
        ({ delivered = 0 } = await send('POST', '/api/push/test'));
      } catch (error) {
        const code = error instanceof ApiResponseError ? error.code : '';
        if (code === 'NoSubscription') { reload(); throw new Error(tn('testNone')); }
        // 伺服器明確說送不出去，不是沒有回應。
        if (code === 'PushFailed') { reload(); throw new Error(tn('testFailed', { reason: (error as Error).message })); }
        throw isUncertain(error) && navigator.onLine === false ? new Error(t('ui.settings.offline')) : error;
      }
    }, tn('testUnsure'));
    if (!done) return;
    setSent(tn('testSent', { count: delivered }));
    reload();
  };
  const remove = (device: PushDevice) => {
    const name = nameOf(device);
    onConfirm({
      title: tn('removeTitle'), name, detail: tn('since', { when: when(device.createdAt) }), action: tn('remove'), danger: true,
      effects: [tn('removeEffect'), tn('removeKeep'), tn('removeAgain')],
      run: async () => {
        await send('DELETE', `/api/push/subscriptions/${encodeURIComponent(device.id)}`).catch((reason) => { if (!(reason instanceof ApiResponseError && reason.status === 404)) throw reason; });
        if (device.isCurrent) await localPush().then((local) => local?.unsubscribe()).catch(() => undefined);
      },
      done: tn('removed', { name }), onDone: reload, onUnsure: reload, focusAfter: 'push-devices',
    });
  };
  return (
    <Group
      id="push-devices" title={tn('devices')} hint={devices?.length ? tn('devicesHint') : undefined}
      foot={!devices ? (push.error
        ? <Notice role="alert" action={<Button type="button" variant="outline" size="sm" onClick={reload}>{t('ui.core.tryAgain')}</Button>}>{tn('devicesUnread')}</Notice>
        : <SkeletonRows count={1} />) : (devices.length > 0 || test.error) && (
        <>
        {sorted.length > FIRST && <Button type="button" variant="ghost" className="-ms-4 justify-self-start text-accent-text" aria-expanded={all} onClick={() => setAll(!all)}>{all ? t('ui.settings.showLess') : t('ui.settings.sessions.all', { count: sorted.length })}</Button>}
        <div className="grid justify-items-start gap-2 border-t border-line pt-4">
          <p className="type-body text-text2">{tn('testHint')}</p>
          <Button type="button" variant="outline" loading={test.busy} onClick={sendTest}>{tn('test')}</Button>
          <p role="status" className="type-body text-text empty:hidden">{sent}</p>
          <StepUpError flush error={test.error} />
        </div>
        </>
      )}
    >
      {devices && (devices.length ? (all ? sorted : sorted.slice(0, FIRST)).map((device) => {
        const name = nameOf(device);
        return (
          <li key={device.id}>
            <Row
              title={<span className="flex flex-wrap items-center gap-x-2 gap-y-0.5">{name}{device.isCurrent && <span className="type-sub rounded-tag bg-accent-soft px-2 py-0.5 font-semibold text-accent-text forced-colors:border">{t('ui.settings.sessions.here')}</span>}</span>}
              detail={device.disabled ? <span className="font-medium text-warn">{tn('dead')}</span> : device.lastSuccessAt ? tn('last', { when: when(device.lastSuccessAt) }) : `${tn('since', { when: when(device.createdAt) })}・${tn('never')}`}
              amount={<Button type="button" variant="outline" size="sm" aria-label={tn('removeName', { name })} onClick={() => remove(device)}>{tn('remove')}</Button>}
            />
          </li>
        );
      }) : <Setting name={tn('devicesNone')} hint={tn('devicesNoneHint')} />)}
    </Group>
  );
}
