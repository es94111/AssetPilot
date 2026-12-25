'use client';

import { Send } from 'lucide-react';
import { useState } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import type { SectionProps } from '../AdminClient';
import { send, useAction } from '../api';
import { API, type EmailProviders } from '../data';
import { MAIL_NAMES } from '../overview/useValues';
import { Failure, HowTo, Loaded, Note, Panel, Values } from '../parts';

const NAMES = ['EMAIL_PROVIDER_PRIMARY', 'EMAIL_PROVIDER_FALLBACK', 'SMTP_HOST', 'SMTP_PORT', 'SMTP_USER', 'SMTP_PASSWORD', 'SMTP_FROM', 'RESEND_API_KEY', 'RESEND_FROM_EMAIL'];

/** 寄信用哪個服務，以及寄一封測試信給自己。 */
export function EmailSection({ canWrite }: SectionProps) {
  const { t } = useT();
  const email = useHomeData<EmailProviders>(API.email);
  const { busy, failure, run } = useAction(email.reload);
  const [sent, setSent] = useState('');
  const test = () => run('test', async () => {
    setSent('');
    // 寄信服務沒有回應時可能等上好幾分鐘，等到有結果為止。
    const { provider, to } = await send('POST', '/api/admin/test-email', undefined, 0);
    setSent(t('ui.admin.email.sent', { to: to ?? '', provider: MAIL_NAMES[provider] ?? provider }));
  });
  return (
    <Panel title={t('ui.admin.email.title')} hint={t('ui.admin.email.hint')}>
      <Loaded from={email} lines={4}>
        {({ primary, fallback, configured }) => {
          const ready = !!(primary || fallback);
          const name = (id: string) => (id ? MAIL_NAMES[id] ?? id : t('ui.admin.value.unset'));
          return (
            <>
              {!ready && <Note tone="warn">{t('ui.admin.email.unset')}</Note>}
              <Values items={[
                { label: t('ui.admin.email.primary'), value: name(primary) }, { label: t('ui.admin.email.fallback'), value: name(fallback), note: ready && !fallback ? t('ui.admin.email.noFallback') : undefined },
                { label: 'SMTP', value: t(configured.smtp ? 'ui.admin.value.set' : 'ui.admin.value.unset') }, { label: 'Resend', value: t(configured.resend ? 'ui.admin.value.set' : 'ui.admin.value.unset') },
              ]} />
              {canWrite && ready && (
                <div className="grid gap-3">
                  <div className="flex flex-wrap items-center gap-3">
                    <Button type="button" variant="outline" loading={!!busy} onClick={test}><Send aria-hidden="true" strokeWidth={1.75} />{t('ui.admin.email.test')}</Button>
                    <span className="type-sub text-text2">{t(busy ? 'ui.admin.email.sending' : 'ui.admin.email.testHint')}</span>
                  </div>
                  {sent && <Note tone="good" role="status">{sent}</Note>}
                  <Failure failure={failure?.text} />
                </div>
              )}
              {canWrite && <HowTo names={NAMES}>{t('ui.admin.email.howTo')}</HowTo>}
            </>
          );
        }}
      </Loaded>
    </Panel>
  );
}
