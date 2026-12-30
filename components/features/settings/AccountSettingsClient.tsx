'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { LoginProblemNote } from '@/components/public/Problem';
import { appleCallbackProblem, type LoginProblem } from '@/lib/loginProblem';
import { Button } from '@/components/ui/button';
import { useHold } from '@/hooks/useHold';
import { Stale } from '../home/Notices';
import { useHomeData } from '../home/useHomeData';
import { Notice } from '../plan/parts';
import '../plan/plan.css';
import { DeleteAccount } from './account/DeleteAccount';
import { Logins, Sessions } from './account/Devices';
import type { Login, Session } from './account/logins';
import { HabitSettings, ProfileSettings } from './account/ProfileSettings';
import { CodesDialog, RecoveryCodes, useRecoveryCodes } from './account/RecoveryCodes';
import { appleOpen, countMethods, googleOpen, type CodeStatus, type LoginConfig, type Passkey, type Profile } from './account/safety';
import { SafetySummary } from './account/SafetySummary';
import { SignOut } from './account/SignOut';
import AppleLinkSettings from './AppleLinkSettings';
import GoogleLinkSettings from './GoogleLinkSettings';
import AddPasskey, { PasskeyRows, PasskeySheet, useAddPasskey } from './PasskeySettings';
import { ConfirmDialog, type Confirmation } from './shared/Confirm';
import { Columns, Group, Setting } from './shared/list';
import { useWhen } from './shared/when';

/** 帳號與安全：先說現在安不安全，再列登入方式、復原碼、裝置與紀錄；個人資料和刪除帳號在旁邊。 */
export default function AccountSettingsClient() {
  const { t } = useT();
  const me = useHomeData<{ user?: Profile }>('/api/auth/me');
  const feeds = useFeeds();
  const { timezone } = useWhen();
  const profile = me.data?.user;
  // 摘要、登入方式和復原碼的高度要讀到才知道，三項到齊再一起出現，下面的才不會往下掉。
  const waiting = [me, feeds.passkeys, feeds.codes, feeds.config].some((feed) => !feed.data && !feed.error);
  const hold = useHold(waiting);
  return (
    <>
      <PageHeader title={t('ui.shell.nav.settings')} />
      {profile && !hold ? (
        <div className="plan-stack">
          {me.error ? <Stale error={me.error} at={me.at} timezone={timezone} onRetry={me.reload} /> : null}
          <Account profile={profile} reload={me.reload} feeds={feeds} />
        </div>
      ) : me.error && !profile ? <LoadErrorState error={me.error} onRetry={me.reload} /> : (
        <Loading>
          <Columns>
            <div className="plan-stack"><Skeleton className="h-72 w-full rounded-card" /><Skeleton className="h-72 w-full rounded-card" /><Skeleton className="h-52 w-full rounded-card" /></div>
            <div className="plan-stack"><Skeleton className="h-48 w-full rounded-card" /><Skeleton className="h-80 w-full rounded-card" /></div>
          </Columns>
        </Loading>
      )}
    </>
  );
}

function useFeeds() {
  return {
    passkeys: useHomeData<{ passkeys?: Passkey[] | null }>('/api/account/passkeys'),
    codes: useHomeData<CodeStatus>('/api/account/recovery-codes'),
    config: useHomeData<LoginConfig>('/api/config'),
    sessions: useHomeData<{ sessions?: Session[] | null }>('/api/account/sessions'),
    logins: useHomeData<{ logs?: Login[] | null }>('/api/user/login-audit'),
  };
}

function Account({ profile, reload, feeds }: { profile: Profile; reload: () => void; feeds: ReturnType<typeof useFeeds> }) {
  const { t } = useT();
  const { passkeys, codes, config, sessions, logins } = feeds;
  const [opened, setOpened] = useState<Passkey | null>(null);
  const [confirmation, setConfirmation] = useState<Confirmation | null>(null);

  const [appleFeedback, setAppleFeedback] = useState<LoginProblem | "linked" | null>(null);

  const keys = passkeys.data ? passkeys.data.passkeys ?? [] : null;
  const methods = keys && config.data ? countMethods(Boolean(profile.googleLinked), config.data, keys.length, profile.appleLinked) : null;
  const refreshLogin = useCallback(() => { passkeys.reload(); reload(); }, [passkeys.reload, reload]); // eslint-disable-line react-hooks/exhaustive-deps -- 只有 reload 會用到
  const adding = useAddPasskey(profile, refreshLogin);
  const recovery = useRecoveryCodes(codes.data, codes.reload, setConfirmation);

  // 為了確認身分而重新登入之後回到這裡，直接停在剛才的那一區。
  const methodsBox = useRef<HTMLDivElement>(null), codesBox = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const url = new URL(window.location.href);
    const error = url.searchParams.get('appleError');
    const linked = url.searchParams.get('appleLinked') === '1';
    if (error || linked) {
      setAppleFeedback(error ? appleCallbackProblem(error) : 'linked');
      url.searchParams.delete('appleError');
      url.searchParams.delete('appleLinked');
      window.history.replaceState(window.history.state, '', url);
    }
    if (url.searchParams.get('open') !== 'security' && !error && !linked) return;
    methodsBox.current?.scrollIntoView({ block: 'start' });
    const title = document.getElementById('sign-in-methods');
    title?.setAttribute('tabindex', '-1'); // 標題平常不能停，加了才接得住焦點
    title?.focus({ preventScroll: true });
  }, []);
  const show = (box: typeof methodsBox) => box.current?.scrollIntoView({ block: 'nearest', behavior: 'smooth' });

  return (
    <Columns data-settings="account">
      <div className="plan-stack">
        <SafetySummary
          methods={methods} codes={codes.data?.remaining ?? null} devices={sessions.data ? (sessions.data.sessions ?? []).length : null}
          failed={Boolean((passkeys.error && !keys) || (codes.error && !codes.data) || (config.error && !config.data))}
          onRetry={() => { passkeys.reload(); codes.reload(); config.reload(); }}
          onAddPasskey={() => { show(methodsBox); void adding.add(); }}
          onMakeCodes={() => { show(codesBox); recovery.make(); }}
        />
        <div ref={methodsBox} className="scroll-mt-32">
          <Group id="sign-in-methods" title={t('ui.settings.methods.title')} hint={t('ui.settings.methods.hint')} foot={<AddPasskey flow={adding} />}>
            <GoogleLinkSettings linked={Boolean(profile.googleLinked)} config={config.data} configFailed={Boolean(config.error)} onlyMethod={methods === 1 && Boolean(config.data && googleOpen(config.data))} onChange={refreshLogin} onConfirm={setConfirmation} />
            {appleFeedback && <li>{appleFeedback === "linked"
              ? <p className="px-(--pad) py-2" role="status">{t('ui.settings.methods.appleLinked')}</p>
              : <LoginProblemNote problem={appleFeedback} />}</li>}
            <AppleLinkSettings linked={Boolean(profile.appleLinked)} webEnabled={config.data?.appleWebEnabled === true}
              globallyEnabled={Boolean(config.data && appleOpen(config.data))}
              onlyMethod={methods === 1 && Boolean(config.data && appleOpen(config.data))} onChange={refreshLogin} onConfirm={setConfirmation} />
            {keys ? (
              keys.length ? <PasskeyRows passkeys={keys} onOpen={setOpened} /> : <Setting name={t('ui.settings.passkey.none')} hint={t('ui.settings.passkey.noneHint')} />
            ) : passkeys.error ? (
              <li className="px-(--pad) py-2"><Notice role="alert" action={<Button type="button" variant="outline" size="sm" onClick={passkeys.reload}>{t('ui.core.tryAgain')}</Button>}>{t('ui.settings.passkey.unread')}</Notice></li>
            ) : <li className="px-(--pad) py-3"><Loading><Skeleton className="w-40" /></Loading></li>}
          </Group>
        </div>
        <div ref={codesBox} className="scroll-mt-32"><RecoveryCodes status={codes.data} failed={Boolean(codes.error)} flow={recovery} onRetry={codes.reload} /></div>
        <Sessions feed={sessions} onConfirm={setConfirmation} />
        <Logins feed={logins} />
      </div>
      <div className="plan-stack">
        <ProfileSettings profile={profile} onChange={reload} />
        <HabitSettings profile={profile} onChange={reload} />
        <Group id="my-data" title={t('ui.settings.data.title')}>
          <Setting name={t('ui.settings.data.export')} hint={t('ui.settings.data.exportHint')} href="/settings/export" />
        </Group>
        <Group id="leave" title={t('ui.settings.leave.title')} foot={<><SignOut risky={methods === 0} /><DeleteAccount email={profile.email} /></>} />
      </div>
      <PasskeySheet passkey={opened} last={methods === 1} onClose={() => setOpened(null)} onChange={refreshLogin} onDelete={setConfirmation} />
      <ConfirmDialog item={confirmation} onClose={() => setConfirmation(null)} />
      <CodesDialog codes={recovery.codes} onClose={recovery.forget} />
    </Columns>
  );
}
