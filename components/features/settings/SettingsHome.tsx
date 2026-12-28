'use client';

import type { ReactNode } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { useIsAdmin } from '@/components/layout/useIsAdmin';
import { Change } from '@/components/ui/Change';
import { Segmented } from '@/components/ui/Segmented';
import { useTheme, type Theme } from '@/hooks/useTheme';
import { useGainColor, type GainColor } from '@/lib/displayPreferences';
import { useHomeData } from '../home/useHomeData';
import '../plan/plan.css';
import { countMethods, judge, type CodeStatus, type LoginConfig, type Passkey, type Profile } from './account/safety';
import { usePush } from './notifications/push';
import { Columns, Group, Setting } from './shared/list';

const THEMES: readonly Theme[] = ['light', 'dark', 'system'];
const GAINS: readonly GainColor[] = ['red', 'green'];

/** 設定的首頁：每一項在哪裡、現在是什麼。少了登入方式或復原碼時，在這裡就看得到。 */
export default function SettingsHome() {
  const { t } = useT();
  const th = (key: string) => t(`ui.settings.home.${key}`);
  const admin = useIsAdmin();
  const { ledgers, activeId } = useActiveLedger();
  const ledger = ledgers.find((item) => item.id === activeId);
  const safety = useSafety();
  const push = usePush().state;
  const known = push === 'on' || push === 'off' || push === 'blocked' || push === 'stopped';
  return (
    <>
      <PageHeader title={t('ui.shell.nav.settings')} tabs={false} />
      <Columns wide="both" className="pt-2 desktop:pt-0" data-settings="home">
        <div className="plan-stack">
          <Group id="settings-you" title={th('you')}>
            <Setting name={th('account')} hint={th('accountHint')} href="/settings/account" value={safety && th(`safety.${safety}`)} tone={safety && safety !== 'good' && safety !== 'single' ? 'warn' : undefined} />
            <Setting name={t('ui.shell.tabs.notifications')} hint={th('notifyHint')} href="/settings/notifications" value={known ? th(`push.${push}`) : undefined} tone={push === 'blocked' || push === 'stopped' ? 'warn' : undefined} />
            <Setting name={th('ledgers')} hint={th('ledgersHint')} href="/settings/ledgers" value={ledger && (ledger.isShared ? ledger.name : t('ledger.personal'))} />
          </Group>
          <Group id="settings-look" title={th('look')} hint={th('lookHint')}>
            <Look />
          </Group>
          <Group id="settings-books" title={th('books')}>
            <Setting name={t('ui.shell.tabs.categories')} hint={th('categoriesHint')} href="/finance/categories" />
            <Setting name={t('ui.shell.tabs.tags')} hint={th('tagsHint')} href="/finance/tags" />
            <Setting name={t('ui.shell.tabs.transfer')} hint={th('transferHint')} href="/settings/export" />
          </Group>
        </div>
        <div className="plan-stack">
          <Group id="settings-links" title={th('links')}>
            <Setting name={t('ui.shell.tabs.ai')} hint={th('aiHint')} href="/settings/mcp" />
            <Setting name={t('ui.shell.tabs.api')} hint={th('apiHint')} href="/settings/api-integration" />
          </Group>
          <Group id="settings-about" title={th('site')}>
            {admin && <Setting name={t('ui.shell.tabs.admin')} hint={th('adminHint')} href="/settings/admin" />}
            <Setting name={t('ui.shell.more.title')} hint={th('moreHint')} href="/more" />
            <Setting name={t('ui.shell.more.credits')} href="/api-credits" />
            <Setting name={t('ui.shell.more.privacy')} href="/privacy" />
            <Setting name={t('ui.shell.more.terms')} href="/terms" />
          </Group>
        </div>
      </Columns>
    </>
  );
}

/** 和帳號頁用同一套判斷。少讀到一樣就不寫，不猜。 */
function useSafety() {
  const me = useHomeData<{ user?: Profile }>('/api/auth/me').data?.user;
  const passkeys = useHomeData<{ passkeys?: Passkey[] | null }>('/api/account/passkeys').data;
  const codes = useHomeData<CodeStatus>('/api/account/recovery-codes').data;
  const config = useHomeData<LoginConfig>('/api/config').data;
  if (!me || !passkeys || !codes || !config) return undefined;
  return judge(countMethods(Boolean(me.googleLinked), config, passkeys.passkeys?.length ?? 0, me.appleLinked), codes.remaining);
}

/** 按了馬上生效，只記在這台裝置。 */
function Look() {
  const { t } = useT();
  const th = (key: string) => t(`ui.settings.home.${key}`);
  const { theme, setTheme } = useTheme();
  const [gain, setGain] = useGainColor();
  return (
    <>
      <Choice name={t('ui.shell.theme.title')}>
        <Segmented label={t('ui.shell.theme.title')} value={theme} onChange={setTheme} options={THEMES.map((value) => ({ value, label: t(`ui.shell.theme.${value}`) }))} />
      </Choice>
      <Choice name={th('gain')} hint={<span className="flex flex-wrap gap-x-3">{th('gainNow')}<Change percent={1.2} /><Change percent={-1.2} /></span>}>
        <Segmented label={th('gain')} value={gain} onChange={setGain} options={GAINS.map((value) => ({ value, label: th(`gains.${value}`) }))} />
      </Choice>
    </>
  );
}

function Choice({ name, hint, children }: { name: string; hint?: ReactNode; children: ReactNode }) {
  return (
    <li>
      <div className="ui-row flex min-h-row-phone flex-wrap items-center justify-between gap-x-4 gap-y-2 py-3">
        <div className="min-w-0"><p className="type-row">{name}</p>{hint && <div className="type-sub text-text2">{hint}</div>}</div>
        {children}
      </div>
    </li>
  );
}
