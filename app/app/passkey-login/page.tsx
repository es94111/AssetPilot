'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { client as webauthnClient } from '@passwordless-id/webauthn';
import { useT } from '@/components/i18n/I18nProvider';
import { AppCallbackStatus } from '@/components/public/AppCallbackStatus';
import { LoginProblemNote, ProblemNote } from '@/components/public/Problem';
import { Button } from '@/components/ui/button';
import { notifyOfflineQueueLogout } from '@/lib/clientOfflineQueue';
import { LoginResponseError, PASSKEY_TIMEOUT, passkeyBlocker, passkeyProblem, readReply, type LoginProblem } from '@/lib/loginProblem';

type Stage = 'starting' | 'verify' | 'returning' | { problem: LoginProblem; /** 真人驗證與挑戰碼還沒用掉，可以在這裡再試。 */ again: boolean } | 'ticket';

export default function MobilePasskeyLoginPage() {
  const { t } = useT();
  const [stage, setStage] = useState<Stage>('starting');
  const handoff = useRef<{ turnstileToken: string; deviceNonce: string } | null>(null);

  const run = useCallback(async () => {
    setStage('starting');
    const { turnstileToken, deviceNonce } = handoff.current!;
    // 此流程僅供 App handoff：缺少 deviceNonce 就無法綁定發起的 App 實例。
    if (!deviceNonce) return setStage('ticket');
    const blocker = passkeyBlocker(window);
    if (blocker) return setStage({ problem: blocker, again: false });
    let asked = 0, sent = false;
    try {
      const { key, challenge } = await readReply<{ key: string; challenge: string }>(await fetch('/api/auth/passkey/challenge', { cache: 'no-store' }));
      setStage('verify');
      asked = Date.now();
      const authentication = await webauthnClient.authenticate({ challenge, userVerification: 'required', timeout: PASSKEY_TIMEOUT });
      sent = true;
      await readReply(await fetch('/api/auth/passkey/login', {
        method: 'POST',
        credentials: 'include',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ authentication, challengeKey: key, turnstileToken }),
      }));
      // 交回 App 前，瀏覽器的登入 Cookie 已經換了，其他分頁要先停止原帳號的同步。
      notifyOfflineQueueLogout();
    } catch (error) {
      const waited = asked && !(error instanceof LoginResponseError) ? Date.now() - asked : 0;
      return setStage({ problem: passkeyProblem(error, waited), again: !sent });
    }
    setStage('returning');
    try {
      const { ticket } = await readReply<{ ticket?: string }>(await fetch(`/api/app/auth-ticket?deviceNonce=${encodeURIComponent(deviceNonce)}`, { method: 'POST', credentials: 'include' }));
      if (!ticket) return setStage('ticket');
      window.location.replace(`assetpilot://auth-ticket?ticket=${encodeURIComponent(ticket)}`);
    } catch {
      setStage('ticket');
    }
  }, []);

  useEffect(() => {
    if (!handoff.current) {
      const params = new URLSearchParams(window.location.search);
      handoff.current = { turnstileToken: params.get('turnstileToken') || '', deviceNonce: params.get('deviceNonce') || '' };
      // 清除網址列中的 turnstileToken/deviceNonce（AUTH-VULN-07）。
      window.history.replaceState({}, '', window.location.pathname);
    }
    void run();
  }, [run]);

  const failed = typeof stage === 'object';
  return (
    <AppCallbackStatus title={t('ui.entry.app.passkeyTitle')} message={failed || stage === 'ticket' ? '' : t(`ui.entry.app.${stage}`)}>
      {stage === 'ticket' && <ProblemNote className="mt-4" title={t('ui.entry.app.ticketTitle')} hint={t('ui.entry.app.backToApp')} />}
      {failed && (
        <div className="mt-4 flex flex-col gap-3">
          <LoginProblemNote problem={stage.problem} />
          {stage.again
            ? <Button type="button" size="lg" onClick={() => void run()}>{t('ui.entry.app.retry')}</Button>
            : <p className="type-body text-text2">{t('ui.entry.app.backToApp')}</p>}
        </div>
      )}
    </AppCallbackStatus>
  );
}
