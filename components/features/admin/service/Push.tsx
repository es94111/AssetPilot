'use client';

import Link from 'next/link';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { buttonVariants } from '@/components/ui/button';
import type { SectionProps } from '../AdminClient';
import { API, type PushKey } from '../data';
import { HowTo, Loaded, Note, Panel, Values } from '../parts';

/** 網頁推播能不能用。每個人要收哪些通知，在自己的「通知」設定。 */
export function PushSection({ canWrite }: SectionProps) {
  const { t } = useT();
  const push = useHomeData<PushKey>(API.push);
  return (
    <Panel title={t('ui.admin.push.title')} hint={t('ui.admin.push.hint')}>
      <Loaded from={push} lines={1}>
        {({ enabled }) => (
          <>
            {!enabled && <Note tone="warn">{t('ui.admin.push.broken')}</Note>}
            <Values items={[{ label: t('ui.admin.push.key'), value: t(enabled ? 'ui.admin.value.set' : 'ui.admin.push.noKey'), note: enabled ? t('ui.admin.push.keyNote') : undefined }]} />
            {enabled && <div><Link href="/settings/notifications" className={buttonVariants({ variant: 'outline' })}>{t('ui.admin.push.try')}</Link></div>}
            {canWrite && <HowTo names={['VAPID_PUBLIC_KEY', 'VAPID_PRIVATE_KEY', 'APP_URL']}>{t('ui.admin.push.howTo')}</HowTo>}
          </>
        )}
      </Loaded>
    </Panel>
  );
}
