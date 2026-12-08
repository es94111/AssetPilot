import {
  ArrowLeft, ArrowUpRight, ChartLine, CloudUpload, Copyright,
  Database, FileText, House, Info, Key, Layers, Mail, MapPin, Plug,
  ShieldCheck, TrendingUp, UserCheck
} from 'lucide-react';
import type { ComponentType, SVGProps } from 'react';

type LucideIcon = ComponentType<SVGProps<SVGSVGElement> & { size?: number | string; strokeWidth?: number | string }>;

import externalApisData from '../../lib/external-apis.json';
import { getTranslator } from '@/lib/i18n/getDictionary';

export const dynamic = 'force-dynamic';

// 資料端以 kebab 名稱字串描述圖示，於此解析為 lucide 元件。
const API_CREDIT_ICONS: Record<string, LucideIcon> = {
  'arrow-left': ArrowLeft,
  'chart-line': ChartLine,
  'cloud-upload': CloudUpload,
  'copyright': Copyright,
  'database': Database,
  'file-text': FileText,
  'house': House,
  'key': Key,
  'layers': Layers,
  'mail': Mail,
  'map-pin': MapPin,
  'plug': Plug,
  'shield-check': ShieldCheck,
  'trending-up': TrendingUp,
  'user-check': UserCheck,
};

function ApiCreditIcon({ name, size = 15 }: { name: string; size?: number }) {
  const Icon = API_CREDIT_ICONS[name] ?? Info;
  return <Icon size={size} strokeWidth={1.8} aria-hidden="true" />;
}

export async function generateMetadata() {
  const t = getTranslator();
  return {
    title: t('public.apiCreditsPage.metadataTitle'),
  };
}

type T = ReturnType<typeof getTranslator>;

function getUsageNotes(t: T) {
  return [
    { icon: 'trending-up', title: t('public.apiCreditsPage.usageNotes.fx.title'), text: t('public.apiCreditsPage.usageNotes.fx.text') },
    { icon: 'chart-line', title: t('public.apiCreditsPage.usageNotes.stock.title'), text: t('public.apiCreditsPage.usageNotes.stock.text') },
    { icon: 'map-pin', title: t('public.apiCreditsPage.usageNotes.audit.title'), text: t('public.apiCreditsPage.usageNotes.audit.text') },
    { icon: 'user-check', title: t('public.apiCreditsPage.usageNotes.login.title'), text: t('public.apiCreditsPage.usageNotes.login.text') },
    { icon: 'cloud-upload', title: t('public.apiCreditsPage.usageNotes.backup.title'), text: t('public.apiCreditsPage.usageNotes.backup.text') },
    { icon: 'mail', title: t('public.apiCreditsPage.usageNotes.email.title'), text: t('public.apiCreditsPage.usageNotes.email.text') },
    { icon: 'file-text', title: t('public.apiCreditsPage.usageNotes.receipt.title'), text: t('public.apiCreditsPage.usageNotes.receipt.text') },
    { icon: 'plug', title: t('public.apiCreditsPage.usageNotes.notifications.title'), text: t('public.apiCreditsPage.usageNotes.notifications.text') },
  ];
}

const SERVICE_KINDS = [
  { id: 'data', icon: 'database' },
  { id: 'auth', icon: 'key' },
  { id: 'email', icon: 'mail' },
  { id: 'backup', icon: 'cloud-upload' },
] as const;

export default async function ApiCreditsPage() {
  const t = getTranslator();
  const usageNotes = getUsageNotes(t);
  const attributionServices = externalApisData.filter((api) => api.attribution).length;

  return (
    <div className="public-info-page min-h-screen bg-slate-950 text-slate-100">
      <nav className="sticky top-0 z-50 border-b border-slate-800 bg-slate-950/90 backdrop-blur">
        <div className="mx-auto flex h-14 w-full max-w-6xl items-center justify-between px-5 sm:px-6">
          <a href="/" className="inline-flex items-center gap-2.5 text-base font-bold text-white">
            <img src="/logo.svg" alt="AssetPilot" className="h-7 w-7" />
            AssetPilot
          </a>
          <a
            href="/"
            className="inline-flex min-h-9 items-center gap-2 rounded-lg border border-sky-300/30 px-3.5 text-xs font-semibold text-sky-200 transition hover:border-sky-200/50 hover:bg-white/5 hover:text-white"
          >
            <ArrowLeft size={14} strokeWidth={1.8} aria-hidden="true" />
            {t('public.common.backHome')}
          </a>
        </div>
      </nav>

      <header className="mx-auto w-full max-w-6xl px-5 pb-8 pt-12 sm:px-6 sm:pb-10 sm:pt-16">
        <div className="grid gap-8 lg:grid-cols-[1.1fr_0.9fr] lg:items-end">
          <div>
            <div className="mb-5 inline-flex items-center gap-2 rounded-lg border border-[var(--border)] bg-[var(--success-bg)] px-3 py-1.5 text-xs font-semibold text-[var(--success)]">
              <Plug size={14} strokeWidth={1.8} aria-hidden="true" />
              {t('public.apiCreditsPage.badge')}
            </div>
            <h1 className="max-w-3xl text-3xl font-extrabold leading-tight text-white sm:text-4xl">
              {t('public.apiCreditsPage.title')}
            </h1>
            <p className="mt-4 max-w-2xl text-sm/7 text-slate-300 sm:text-base/8">
              {t('public.apiCreditsPage.description')}
            </p>
          </div>

          <div className="grid grid-cols-2 gap-3">
            {[
              { label: t('public.apiCreditsPage.stats.externalServices'), value: externalApisData.length, icon: 'layers' },

              { label: t('public.apiCreditsPage.stats.attributionRequired'), value: attributionServices, icon: 'copyright' },
            ].map((item) => (
              <div key={item.label} className="rounded-xl border border-white/10 bg-white/[0.06] px-3 py-4 text-center shadow-sm backdrop-blur">
                <ApiCreditIcon name={item.icon} />
                <p className="mt-2 text-2xl font-bold text-white">{item.value}</p>
                <p className="mt-1 text-[11px] font-medium text-slate-400">{item.label}</p>
              </div>
            ))}
          </div>
        </div>
      </header>

      <main className="mx-auto w-full max-w-6xl px-5 pb-20 sm:px-6">
        <section className="mb-5 grid gap-4 sm:grid-cols-2 md:grid-cols-4">
          {SERVICE_KINDS.map((kind) => (
            <div key={kind.id} className="rounded-xl border border-white/10 bg-white/[0.05] p-5 shadow-sm backdrop-blur">
              <div className="flex items-center justify-between gap-4">
                <div>
                  <p className="text-xs font-semibold text-slate-400">{t(`public.apiCreditsPage.serviceKinds.${kind.id}`)}</p>
                  <p className="mt-1 text-2xl font-bold text-white">{externalApisData.filter((api) => api.category === kind.id).length}</p>
                </div>
                <span className="flex h-10 w-10 items-center justify-center rounded-lg bg-sky-300/10 text-sky-200">
                  <ApiCreditIcon name={kind.icon} />
                </span>
              </div>
            </div>
          ))}
        </section>

        <section className="mb-5 rounded-xl border border-white/10 bg-white/[0.05] p-5 shadow-sm backdrop-blur sm:p-6">
          <div className="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
            <div>
              <h2 className="text-xl font-bold text-white">{t('public.apiCreditsPage.transparencyTitle')}</h2>
              <p className="mt-2 max-w-2xl text-sm/7 text-slate-300">
                {t('public.apiCreditsPage.transparencyText')}
              </p>
            </div>
            <span data-tone="success" className="inline-flex w-fit items-center gap-2 rounded-lg border border-[var(--border)] bg-[var(--success-bg)] px-3 py-1.5 text-xs font-semibold text-[var(--success)]">
              <ShieldCheck size={14} strokeWidth={1.8} aria-hidden="true" />
              {t('public.apiCreditsPage.minNecessary')}
            </span>
          </div>

          <div className="mt-5 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
            {usageNotes.map((note) => (
              <div key={note.title} className="rounded-lg border border-[var(--border)] bg-[var(--surface-subtle)] p-4">
                <div className="mb-3 flex h-9 w-9 items-center justify-center rounded-lg bg-sky-300/10 text-sky-200">
                  <ApiCreditIcon name={note.icon} />
                </div>
                <h3 className="text-sm font-bold text-white">{note.title}</h3>
                <p className="mt-2 text-sm/6 text-slate-300">{note.text}</p>
              </div>
            ))}
          </div>
        </section>

        <section className="mb-5 rounded-xl border border-white/10 bg-white/[0.05] p-5 shadow-sm backdrop-blur sm:p-6">
          <div className="flex flex-col gap-3 border-b border-white/10 pb-5 sm:flex-row sm:items-end sm:justify-between">
            <div>
              <h2 className="text-xl font-bold text-white">{t('public.apiCreditsPage.serviceListTitle')}</h2>
              <p className="mt-2 text-sm/7 text-slate-300">
                {t('public.apiCreditsPage.serviceSummary', { total: externalApisData.length })}
              </p>
            </div>
            <a
              href="/privacy"
              className="inline-flex min-h-9 w-fit items-center gap-2 rounded-lg border border-sky-300/25 px-3.5 text-xs font-semibold text-sky-200 transition hover:border-sky-200/50 hover:bg-white/5 hover:text-white"
            >
              <ShieldCheck size={14} strokeWidth={1.8} aria-hidden="true" />
              {t('public.common.privacy')}
            </a>
          </div>

          <div className="mt-5 grid gap-4 lg:grid-cols-2">
            {externalApisData.map((api) => (
              <article key={api.name} className="rounded-xl border border-[var(--border)] bg-[var(--surface-subtle)] p-5">
                <div className="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
                  <div className="min-w-0">
                    <h3 className="text-lg font-bold text-white">{api.name}</h3>
                    <p className="mt-2 text-sm/7 text-slate-300">{api.description}</p>
                  </div>
                  <a
                    href={api.url}
                    target="_blank"
                    rel="noreferrer"
                    className="inline-flex min-h-9 shrink-0 items-center justify-center gap-2 rounded-lg border border-white/10 px-3 text-xs font-semibold text-sky-200 transition hover:border-sky-200/50 hover:bg-white/5 hover:text-white"
                  >
                    {t('public.apiCreditsPage.officialSite')}
                    <ArrowUpRight size={11} strokeWidth={1.8} aria-hidden="true" />
                  </a>
                </div>

                {api.attribution && (
                  <div className="mt-4 rounded-lg border border-[var(--warning-border)] bg-[var(--warning-bg)] px-4 py-3 text-sm/6 text-[var(--today-text)]">
                    <Info size={14} strokeWidth={1.8} aria-hidden="true" className="me-2 inline" />
                    {api.attribution}
                  </div>
                )}
              </article>
            ))}
          </div>
        </section>

        <footer className="border-t border-white/10 pt-6 text-center text-xs text-slate-400">
          <p>{t('public.common.lastUpdated', { date: t('public.common.dates.apiCredits') })}</p>
          <div className="mt-3 flex flex-wrap justify-center gap-5">
            <a href="/privacy" className="inline-flex items-center gap-1.5 text-sky-200">
              <ShieldCheck size={14} strokeWidth={1.8} aria-hidden="true" />
              {t('public.common.privacy')}
            </a>
            <a href="/terms" className="inline-flex items-center gap-1.5 text-sky-200">
              <FileText size={14} strokeWidth={1.8} aria-hidden="true" />
              {t('public.common.terms')}
            </a>
            <a href="/" className="inline-flex items-center gap-1.5 text-sky-200">
              <House size={14} strokeWidth={1.8} aria-hidden="true" />
              {t('public.common.backHome')}
            </a>
          </div>
        </footer>
      </main>
    </div>
  );
}
