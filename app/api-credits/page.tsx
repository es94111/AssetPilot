import { ArrowUpRight, Info } from 'lucide-react';
import Link from 'next/link';
import externalApisData from '@/lib/external-apis.json';
import { EntryPage, EntrySky } from '@/components/public/EntrySky';
import { getTranslator } from '@/lib/i18n/getDictionary';

export async function generateMetadata() {
  return { title: getTranslator()('public.apiCreditsPage.metadataTitle') };
}

const USES = ['fx', 'stock', 'audit', 'login', 'backup', 'email', 'receipt', 'notifications'] as const;
const KINDS = ['data', 'auth', 'email', 'push', 'backup', 'protect'] as const;
const of = (kind: string) => externalApisData.filter((api) => api.category === kind);

/** 會連到哪些外部服務、什麼時候連、送出什麼。版面和條款、隱私權相同：上面一條天空，標題在左、內容在右。 */
export default function ApiCreditsPage() {
  const t = getTranslator();
  const page = (key: string, vars?: Record<string, string | number>) => t(`public.apiCreditsPage.${key}` as Parameters<typeof t>[0], vars);
  const kinds = KINDS.map((kind) => t('ui.outside.credits.kind', { name: page(`serviceKinds.${kind}`), count: of(kind).length })).join('、');
  return (
    <EntryPage>
      <header className="entry-air entry-band">
        <EntrySky />
        <div className="mx-auto max-w-content px-4 pt-2 tablet:px-8">
          <Link href="/" className="type-row inline-flex min-h-11 items-center gap-2.5 font-semibold" aria-label={`AssetPilot ${t('public.common.backHome')}`}>
            <img src="/logo.svg" alt="" width="32" height="32" className="size-8" />
            AssetPilot
          </Link>
          <h1 className="entry-heading mt-8">{page('title')}</h1>
          <p className="type-row mt-2 max-w-[38em] font-normal text-pretty text-sky-text2">{page('description')}</p>
          <p className="type-sub mt-2 text-sky-text2">{t('public.common.lastUpdated', { date: t('public.common.dates.apiCredits') })}</p>
        </div>
      </header>

      <main className="mx-auto grid w-full max-w-content gap-y-14 px-4 pt-6 tablet:px-8 desktop:pt-10">
        <Part id="uses" title={t('ui.outside.credits.when')} hint={page('transparencyText')}>
          <dl>
            {USES.map((use) => (
              <div key={use} className="grid gap-x-8 gap-y-1 border-t border-line py-4 first:border-t-0 first:pt-0 tablet:grid-cols-[9rem_minmax(0,1fr)]">
                <dt className="type-section">{page(`usageNotes.${use}.title`)}</dt>
                <dd className="type-row max-w-[38em] font-normal text-pretty text-text2">{page(`usageNotes.${use}.text`)}</dd>
              </div>
            ))}
          </dl>
        </Part>
        <Part id="services" title={t('ui.outside.credits.list')} hint={t('ui.outside.credits.counts', { total: externalApisData.length, kinds, marked: externalApisData.filter((api) => api.attribution).length })}>
          <div className="grid gap-6">
            {KINDS.map((kind) => (
              <section key={kind} aria-labelledby={`kind-${kind}`}>
                <h3 id={`kind-${kind}`} className="type-body mb-2 font-semibold text-text2">{page(`serviceKinds.${kind}`)}</h3>
                <ul className="rounded-card bg-surface px-4 shadow-card tablet:px-5 dark:border dark:border-line forced-colors:border">
                  {of(kind).map((api) => (
                    <li key={api.name} className="flex flex-wrap items-center gap-x-6 border-t border-line py-3 first:border-t-0">
                      <div className="min-w-0 flex-1 basis-60">
                        <h4 className="type-section [overflow-wrap:anywhere]">{api.name}</h4>
                        <p className="type-row mt-0.5 font-normal text-pretty text-text2">{api.description}</p>
                        {api.attribution && <p className="type-body mt-2 flex gap-2 text-text"><Info aria-hidden="true" strokeWidth={1.75} className="mt-0.5 size-[1.125rem] shrink-0 text-text2" />{api.attribution}</p>}
                      </div>
                      <a href={api.url} target="_blank" rel="noreferrer" aria-label={t('ui.outside.credits.site', { name: api.name })} className="type-body inline-flex min-h-12 items-center gap-1 rounded-tag font-semibold text-accent-text underline-offset-4 hover:underline">
                        {page('officialSite')}<ArrowUpRight aria-hidden="true" className="size-4" />
                      </a>
                    </li>
                  ))}
                </ul>
              </section>
            ))}
          </div>
          <p className="type-body mt-4 text-text2">{page('serviceSummary', { total: externalApisData.length })}</p>
        </Part>
      </main>

      <footer className="mx-auto mt-14 w-full max-w-content px-4 pb-6 tablet:px-8">
        <nav aria-label={t('ui.entry.home.footerNav')} className="type-body flex flex-wrap gap-x-6 border-t border-line pt-3 [&_a]:inline-flex [&_a]:min-h-11 [&_a]:items-center [&_a]:font-semibold [&_a]:text-accent-text [&_a:hover]:underline [&_a]:underline-offset-4">
          <Link href="/privacy">{t('public.common.privacy')}</Link>
          <Link href="/terms">{t('public.common.terms')}</Link>
          <Link href="/">{t('public.common.backHome')}</Link>
        </nav>
      </footer>
    </EntryPage>
  );
}

function Part({ id, title, hint, children }: { id: string; title: string; hint: string; children: React.ReactNode }) {
  return (
    <section aria-labelledby={id} className="grid gap-x-12 gap-y-5 desktop:grid-cols-[18rem_minmax(0,1fr)]">
      <div>
        <h2 id={id} className="entry-heading scroll-mt-8">{title}</h2>
        <p className="type-body mt-2 max-w-[38em] text-pretty text-text2">{hint}</p>
      </div>
      <div className="min-w-0">{children}</div>
    </section>
  );
}
