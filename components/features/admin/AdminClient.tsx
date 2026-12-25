'use client';

import { ChevronLeft } from 'lucide-react';
import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import { useEffect, useRef, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { ApiResponseError } from '@/lib/clientApi';
import './admin.css';
import { BackupSection } from './storage/Backup';
import { PhotosSection } from './storage/Photos';
import { JobsProvider } from './jobs';
import { attention } from './overview/attention';
import { Overview } from './overview/Overview';
import { useOverview } from './overview/useOverview';
import { Note } from './parts';
import { LoginsSection } from './people/Logins';
import { SignupSection } from './people/Signup';
import { UsersSection } from './people/Users';
import { ADMIN_PATH, GROUPS, hrefOf, sectionFrom, type SectionId } from './sections';
import { AuditSection } from './security/Audit';
import { CertsSection } from './security/Certs';
import { KeysSection } from './security/Keys';
import { TimeSection } from './security/Time';
import { EmailSection } from './service/Email';
import { NotificationAiSection } from './service/NotificationAi';
import { PushSection } from './service/Push';
import { ReportsSection } from './service/Reports';
import { StocksSection } from './service/Stocks';

export interface SectionProps { canWrite: boolean; /** 改到自己的權限時，整頁要重新確認身分。 */ onRoleChanged: () => void }

const SECTIONS: Record<SectionId, (props: SectionProps) => ReactNode> = {
  users: UsersSection, signup: SignupSection, logins: LoginsSection, email: EmailSection, push: PushSection, reports: ReportsSection, stocks: StocksSection,
  ai: NotificationAiSection, photos: PhotosSection, backup: BackupSection, audit: AuditSection, keys: KeysSection, certs: CertsSection, time: TimeSection,
};

/** 後台。沒有 ?tab= 時是首頁：先說有沒有事要處理，再列出每一區目前的值。電腦左邊固定有分區清單。 */
export default function AdminClient({ canWrite, onRoleChanged }: SectionProps) {
  const { t } = useT();
  const current = sectionFrom(useSearchParams().get('tab'));
  const overview = useOverview(canWrite);
  const heading = useRef<HTMLHeadingElement>(null);
  const first = useRef(true);
  // 手機換到另一區時，剛才按的連結不見了，焦點要跟著到新的標題。
  useEffect(() => {
    if (first.current) { first.current = false; return; }
    if (document.activeElement === document.body) heading.current?.focus({ preventScroll: true });
    window.scrollTo(0, 0);
  }, [current]);

  // 管理員的來源位址沒有在名單裡時，每一區都會被拒絕，說一次就好。
  const refused = overview.settings.error;
  if (refused instanceof ApiResponseError && refused.status === 403) return <LoadErrorState error={refused} onRetry={overview.settings.reload} />;

  const todo = attention(overview.snapshot, overview.now).filter((item) => item.tone === 'bad' || item.tone === 'warn');
  const toneOf = (id: SectionId) => todo.find((item) => item.section === id)?.tone;
  const Section = current && SECTIONS[current];
  return (
    <JobsProvider>
      <div className="ad-layout">
        <nav aria-label={t('ui.admin.nav')} className="ad-side">
          <Link href={ADMIN_PATH} aria-current={current ? undefined : 'page'}>{t('ui.admin.home')}</Link>
          {GROUPS.map((group) => (
            <div key={group.id}>
              <h2>{t(`ui.admin.groups.${group.id}`)}</h2>
              {group.items.map(({ id, icon: Icon }) => {
                const tone = toneOf(id);
                return (
                  <Link key={id} href={hrefOf(id)} aria-current={id === current ? 'page' : undefined}>
                    <Icon aria-hidden="true" strokeWidth={1.75} />
                    {t(`ui.admin.sections.${id}`)}
                    {tone && <><i data-tone={tone} aria-hidden="true" /><span className="sr-only">{t('ui.admin.needsLook')}</span></>}
                  </Link>
                );
              })}
            </div>
          ))}
        </nav>
        <div className="ad-main">
          {current && (
            <div>
              <Link href={ADMIN_PATH} className="ad-back type-body -ms-1 inline-flex min-h-12 items-center gap-0.5 rounded-tag px-1 font-semibold text-accent-text hover:underline hover:underline-offset-4">
                <ChevronLeft aria-hidden="true" className="size-5" />{t('ui.admin.home')}
              </Link>
              <h2 ref={heading} id="admin-heading" tabIndex={-1} className="type-title outline-none">{t(`ui.admin.sections.${current}`)}</h2>
              <p className="type-body mt-1 max-w-[42em] text-pretty text-text2">{t(`ui.admin.about.${current}`)}</p>
            </div>
          )}
          {!canWrite && <Note>{t(current ? 'ui.admin.readOnlyHere' : 'ui.admin.readOnly')}</Note>}
          {Section ? <Section canWrite={canWrite} onRoleChanged={onRoleChanged} /> : <Overview {...overview} canWrite={canWrite} heading={heading} />}
        </div>
      </div>
    </JobsProvider>
  );
}
