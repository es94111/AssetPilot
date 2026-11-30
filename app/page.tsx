import Link from "next/link";
import type { ComponentType } from "react";
import { ArrowRight, ArrowUpRight } from "lucide-react";
import { redirect } from "next/navigation";
import {
  KawaiiCoinBadge,
  KawaiiGoalStarIcon,
  KawaiiGridBentoIcon,
  KawaiiLedgerBookIcon,
  KawaiiLockHeartIcon,
  KawaiiPilotMascot,
  KawaiiPlusHeartIcon,
  KawaiiShieldCheckIcon,
  KawaiiSparkleIcon,
  KawaiiStockSproutIcon,
  KawaiiWalletIcon,
  type KawaiiIconProps,
} from "@/components/icons/KawaiiIcons";
import { getSession } from "@/lib/auth";
import { getTranslator } from "@/lib/i18n/getDictionary";

type T = ReturnType<typeof getTranslator>;

const PILLAR_ICONS: Record<string, { icon: ComponentType<KawaiiIconProps>; frame: string }> = {
  finance: {
    icon: KawaiiWalletIcon,
    frame: "border-pink-300/60 bg-pink-500/12 dark:border-pink-400/25",
  },
  stocks: {
    icon: KawaiiStockSproutIcon,
    frame: "border-emerald-300/60 bg-emerald-500/12 dark:border-emerald-400/25",
  },
  security: {
    icon: KawaiiLockHeartIcon,
    frame: "border-violet-300/60 bg-violet-500/12 dark:border-violet-400/25",
  },
  selfHosted: {
    icon: KawaiiLedgerBookIcon,
    frame: "border-amber-300/60 bg-amber-500/12 dark:border-amber-400/25",
  },
};

const STAT_ICONS: Record<string, ComponentType<KawaiiIconProps>> = {
  modules: KawaiiGridBentoIcon,
  encryption: KawaiiShieldCheckIcon,
  stockSource: KawaiiStockSproutIcon,
  precision: KawaiiGoalStarIcon,
};

function getFeaturePillars(t: T) {
  return [
    ["finance", t("public.home.pillars.finance.title"), t("public.home.pillars.finance.tag")],
    ["stocks", t("public.home.pillars.stocks.title"), t("public.home.pillars.stocks.tag")],
    ["security", t("public.home.pillars.security.title"), t("public.home.pillars.security.tag")],
    ["selfHosted", t("public.home.pillars.selfHosted.title"), t("public.home.pillars.selfHosted.tag")],
  ].map(([key, title, tag]) => ({
    key,
    title,
    tag,
    items: ["one", "two", "three", "four"].map((item) =>
      t(("public.home.pillars." + key + ".items." + item) as Parameters<T>[0]),
    ),
  }));
}

function getStats(t: T) {
  return ["modules", "encryption", "stockSource", "precision"].map((key) => ({
    key,
    value: t(("public.home.stats." + key + ".value") as Parameters<T>[0]),
    label: t(("public.home.stats." + key + ".label") as Parameters<T>[0]),
    sublabel: t(("public.home.stats." + key + ".sublabel") as Parameters<T>[0]),
  }));
}

const STACK = [
  "Next.js 16", "React 19", "Tailwind CSS v4", "PostgreSQL",
  "JWT + WebAuthn", "OpenAPI 3.2.0", "Chart.js", "Docker multi-arch",
];

export default async function Home() {
  const session = await getSession();
  const t = getTranslator();
  if (session) redirect("/dashboard");

  return (
    <main className="public-home relative overflow-x-clip">
      {/* Decorative soft pastel clouds & sparkles */}
      <div className="pointer-events-none absolute inset-x-0 top-0 overflow-hidden" aria-hidden="true">
        <div className="mx-auto h-72 max-w-6xl">
          <div className="absolute -top-24 start-8 h-64 w-64 rounded-full bg-[var(--primary-light-bg)] opacity-80 blur-3xl" />
          <div className="absolute top-16 end-10 h-72 w-72 rounded-full bg-[var(--net-bg)] opacity-70 blur-3xl" />
        </div>
      </div>

      <div className="home-shell relative z-10">
        <header className="home-header">
          <Link href="/" className="home-brand" aria-label="AssetPilot">
            <img src="/logo.svg" width="44" height="44" alt="" />
            <span><strong>AssetPilot</strong><small>{t("public.home.tagline")}</small></span>
          </Link>
          <div className="home-header-actions">
            <Link href="/login" className="home-button home-button-small rounded-full">
              <KawaiiCoinBadge size={17} aria-hidden="true" />
              <span>{t("public.home.login")}</span>
              <ArrowUpRight size={16} aria-hidden="true" />
            </Link>
          </div>
        </header>

        <section className="home-hero" aria-labelledby="home-title">
          <div className="home-hero-copy">
            <h1 id="home-title">{t("public.home.headline1")}<span>{t("public.home.headline2")}</span></h1>
            <p className="home-badge inline-flex items-center gap-2 rounded-full border border-[var(--border)] bg-[var(--surface)] px-3.5 py-1.5 shadow-xs">
              <KawaiiSparkleIcon size={16} aria-hidden="true" />
              {t("public.home.badge")}
            </p>
            <p className="home-lead">
              {t("public.home.leadBefore")}
              <strong>{t("public.home.leadStrong")}</strong>
              {t("public.home.leadAfter")}
            </p>
            <div className="home-hero-actions">
              <Link href="/login" className="home-button rounded-full">
                <KawaiiPlusHeartIcon size={18} aria-hidden="true" />
                {t("public.home.startUsing")}
                <ArrowRight size={18} aria-hidden="true" />
              </Link>
              <Link href="#home-setup-title" className="home-text-link">
                {t("public.home.createFirst")} <ArrowUpRight size={16} aria-hidden="true" />
              </Link>
            </div>
          </div>
          <div className="home-hero-aside rounded-3xl">
            <div className="home-aside-heading">
              <span className="inline-flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl bg-[var(--primary-light-bg)]/90 shadow-xs" aria-hidden="true">
                <KawaiiPilotMascot size={42} aria-hidden="true" />
              </span>
              <span className="flex items-center gap-1.5">
                AssetPilot
                <KawaiiSparkleIcon size={16} aria-hidden="true" />
              </span>
            </div>
            <p>{t("public.home.preLoginNote")}</p>
            <ul>
              {["openSource", "encrypted", "noCloudLock", "docker", "openapi"].map((key) => {
                const chip = t(("public.home.chips." + key) as Parameters<T>[0]);
                return (
                  <li key={key}>
                    <KawaiiSparkleIcon size={16} aria-hidden="true" />
                    <span>{chip}</span>
                  </li>
                );
              })}
            </ul>
          </div>
        </section>

        <section className="home-proof" aria-label={t("public.home.whyLabel")}>
          {getStats(t).map((stat) => {
            const StatIcon = STAT_ICONS[stat.key] ?? KawaiiSparkleIcon;
            return (
              <div key={stat.label}>
                <span aria-hidden="true" className="mb-2 inline-flex h-9 w-9 items-center justify-center rounded-xl border border-[var(--border)] bg-[var(--surface)] shadow-xs">
                  <StatIcon size={20} aria-hidden="true" />
                </span>
                <strong>{stat.value}</strong>
                <span>{stat.label}</span>
                <small>{stat.sublabel}</small>
              </div>
            );
          })}
        </section>

        <section className="home-features" aria-labelledby="home-features-title">
          <div className="home-section-intro">
            <h2 id="home-features-title">{t("public.home.whyTitle")}</h2>
            <p>{t("public.home.whyDescription")}</p>
          </div>
          <div className="home-feature-list">
            {getFeaturePillars(t).map((pillar) => {
              const visual = PILLAR_ICONS[pillar.key] ?? PILLAR_ICONS.finance;
              const PillarIcon = visual.icon;
              return (
                <article className="home-feature" key={pillar.title}>
                  <div className="home-feature-heading">
                    <div className="mb-2 inline-flex items-center gap-2">
                      <span aria-hidden="true" className={`inline-flex h-9 w-9 items-center justify-center rounded-xl border shadow-xs ${visual.frame}`}>
                        <PillarIcon size={20} aria-hidden="true" />
                      </span>
                      <span>{pillar.tag}</span>
                    </div>
                    <h3>{pillar.title}</h3>
                  </div>
                  <ul>
                    {pillar.items.map((item) => (
                      <li key={item}>
                        <KawaiiSparkleIcon size={16} aria-hidden="true" />
                        <span>{item}</span>
                      </li>
                    ))}
                  </ul>
                </article>
              );
            })}
          </div>
        </section>

        <section className="home-setup" aria-labelledby="home-setup-title">
          <div>
            <h2 id="home-setup-title">{t("public.home.quickStartTitle")}</h2>
            <p>{t("public.home.quickStartDescription")}</p>
            <a className="home-text-link" href="https://github.com/es94111/AssetPilot#部署教學">
              {t("public.home.quickStartDocs")} <ArrowUpRight size={16} aria-hidden="true" />
            </a>
          </div>
          <div className="home-terminal">
            <div className="home-terminal-bar"><span>Docker Compose</span><span>AssetPilot</span></div>
            <pre><code>{"git clone https://github.com/es94111/AssetPilot.git\ncd AssetPilot\nAPP_URL=https://your-domain.example docker compose up -d"}</code></pre>
          </div>
        </section>

        <section className="home-tech" aria-labelledby="home-tech-title">
          <div><h2 id="home-tech-title">{t("public.home.techTitle")}</h2><p>{t("public.home.techDescription")}</p></div>
          <ul>{STACK.map((item) => <li key={item}>{item}</li>)}</ul>
        </section>

        <footer className="home-footer">
          <p>{t("public.home.footer")}</p>
          <nav aria-label="頁尾導覽">
            <Link href="/privacy">{t("public.common.privacy")}</Link>
            <Link href="/terms">{t("public.common.terms")}</Link>
            <Link href="/api-credits">{t("public.common.apiCredits")}</Link>
          </nav>
        </footer>
      </div>
    </main>
  );
}
