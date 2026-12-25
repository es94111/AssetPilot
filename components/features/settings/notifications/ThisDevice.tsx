'use client';

import { BellOff, BellRing } from 'lucide-react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { cn } from '@/lib/utils';
import { StepUpError } from '../Reauth';
import { send, useAct } from '../shared/act';
import { localPush, subscribeHere, type usePush } from './push';
import { blockedSteps } from './pushState';

/** 這台裝置收不收得到通知。收不到時說原因，並給得出下一步。 */
export function ThisDevice({ push }: { push: ReturnType<typeof usePush> }) {
  const { t } = useT();
  const tn = (key: string) => t(`ui.settings.notify.${key}`);
  const toast = useToast();
  const { state, publicKey, reload, look } = push;
  const { busy, error, run } = useAct(reload);

  const turnOn = async () => {
    const done = await run(async () => {
      // 權限要在按下去的當下問，等到讀完別的東西才問，瀏覽器會擋下。
      const answer = Notification.permission === 'default' ? await Notification.requestPermission() : Notification.permission;
      look();
      if (answer !== 'granted') throw new Error(tn(answer === 'denied' ? (state === 'blocked' ? 'stillBlocked' : 'blockedHint') : 'notAsked'));
      const subscription = await subscribeHere(publicKey).catch(() => { throw new Error(tn('serviceDown')); });
      await send('POST', '/api/push/subscriptions', { subscription: subscription.toJSON() });
    });
    if (!done) return;
    toast(tn('turnedOn'), 'success');
    reload();
  };
  const turnOff = async () => {
    const done = await run(async () => {
      const subscription = await localPush();
      if (!subscription) return;
      // 先請伺服器刪除，再取消這台裝置的。反過來會留下送不到的裝置。
      await send('POST', '/api/push/unsubscribe', { endpoint: subscription.endpoint });
      await subscription.unsubscribe().catch(() => undefined);
    });
    if (!done) return;
    toast(tn('turnedOff'), 'success');
    reload();
  };

  if (state === 'loading') {
    return <Card className="desktop:p-6"><Loading className="grid gap-3"><Skeleton className="h-7 w-52" /><Skeleton className="w-64 max-w-full" /><Skeleton className="h-11 w-32" /></Loading></Card>;
  }
  const on = state === 'on';
  const steps = state === 'blocked' ? blockedSteps(navigator.userAgent, navigator.maxTouchPoints) : state === 'install' ? 'install' : null;
  const button = state === 'off' ? 'turnOn' : state === 'stopped' ? 'turnOnAgain' : state === 'blocked' ? 'recheck' : null;
  const Icon = on ? BellRing : BellOff;
  return (
    <Card className="desktop:p-6" aria-labelledby="push-title" data-push={state}>
      <div className="flex items-start gap-3">
        <span aria-hidden="true" className={cn('grid size-11 shrink-0 place-items-center rounded-control', on ? 'bg-accent-soft text-accent-text' : state === 'off' ? 'bg-surface2 text-text2' : 'bg-warn-soft text-warn')}><Icon strokeWidth={1.75} className="size-6" /></span>
        <div className="min-w-0 flex-1" role="status">
          <h2 id="push-title" className="type-sub font-medium text-text2">{tn('title')}</h2>
          <p className="type-title text-pretty">{tn(state)}</p>
          <p className="type-body mt-0.5 text-pretty text-text2">{tn(`${state}Hint`)}</p>
        </div>
      </div>
      {steps && <ol className="type-body mt-4 grid list-decimal gap-1.5 rounded-control bg-surface2 py-3.5 ps-9 pe-4 text-text forced-colors:border">{tn(`steps.${steps}`).split('\n').map((step) => <li key={step}>{step}</li>)}</ol>}
      <div className="mt-4 grid justify-items-start gap-3 empty:hidden">
        <StepUpError flush error={error} />
        {button && <Button type="button" variant="secondary" loading={busy} onClick={turnOn}>{tn(button)}</Button>}
        {on && <Button type="button" variant="outline" loading={busy} onClick={turnOff}>{tn('turnOff')}</Button>}
        {state === 'unread' && <Button type="button" variant="outline" onClick={reload}>{t('ui.core.tryAgain')}</Button>}
      </div>
    </Card>
  );
}
