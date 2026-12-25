'use client';

import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import '../plan/plan.css';
import './connect/connect.css';
import { Tokens } from './connect/Tokens';
import { Webhooks } from './connect/Webhooks';
import { Columns } from './shared/list';

/** API 權杖與 Webhook。給寫程式的人用，一打開就先說清楚。 */
export default function ApiIntegrationSettingsClient() {
  const { t } = useT();
  return (
    <div>
      <PageHeader title={t('ui.shell.nav.settings')} />
      <p className="type-body px-1 pb-3 text-pretty text-text2 desktop:pt-2">{t('ui.api.who')}</p>
      <Columns wide="both" className="[&>div]:items-start [&>div]:desktop:pt-0">
        <Tokens />
        <Webhooks />
      </Columns>
    </div>
  );
}
