import Link from "next/link";
import type { ComponentType } from "react";
import { ArrowRight, ArrowUpRight, Check, ChevronDown } from "lucide-react";
import { redirect } from "next/navigation";
import {
  KawaiiLedgerBookIcon,
  KawaiiLockHeartIcon,
  KawaiiStockSproutIcon,
  KawaiiWalletIcon,
  type KawaiiIconProps,
} from "@/components/icons/KawaiiIcons";
import LedgerPreview from "@/components/public/LedgerPreview";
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

function getFeaturePillars(t: T) {
  return [
    ["finance", t("public.home.pillars.finance.title")],
    ["stocks", t("public.home.pillars.stocks.title")],
    ["security", t("public.home.pillars.security.title")],
    ["selfHosted", t("public.home.pillars.selfHosted.title")],
  ].map(([key, title]) => ({
    key,
    title,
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
    <main className="public-home">
      <div className="home-shell">
        <header className="home-header">
          <Link href="/" className="home-brand" aria-label="AssetPilot">
            <img src="/logo.svg" width="44" height="44" alt="" />
            <span><strong>AssetPilot</strong><small>{t("public.home.tagline")}</small></span>
          </Link>
          <nav className="home-header-actions" aria-label={t("shell.mainNav")}>
            <a className="home-section-link" href="#home-features-title">{t("public.home.featuresLink")}</a>
            <a className="home-section-link" href="#home-setup-title">{t("public.home.createFirst")}</a>
            <Link href="/login" className="home-login-link">
              {t("public.home.login")} <ArrowUpRight size={16} aria-hidden="true" />
            </Link>
          </nav>
        </header>

        <section className="home-hero" aria-labelledby="home-title">
          <div className="home-hero-copy">
            <h1 id="home-title">{t("public.home.headline1")}<span>{t("public.home.headline2")}</span></h1>
            <p className="home-lead">
              {t("public.home.leadBefore")}<strong>{t("public.home.leadStrong")}</strong>{t("public.home.leadAfter")}
            </p>
            <div className="home-hero-actions">
              <Link href="/login" className="home-button">
                {t("public.home.startUsing")} <ArrowRight size={18} aria-hidden="true" />
              </Link>
              <a href="#home-setup-title" className="home-text-link">
                {t("public.home.createFirst")} <ChevronDown size={16} aria-hidden="true" />
              </a>
            </div>
          </div>
          <LedgerPreview />
        </section>

        <section className="home-features" aria-labelledby="home-features-title">
          <div className="home-section-intro">
            <h2 id="home-features-title">{t("public.home.whyTitle")}</h2>
            <p>{t("public.home.whyDescription")}</p>
          </div>
          <div className="home-feature-list">
            {getFeaturePillars(t).map((pillar) => {
              const { icon: PillarIcon, frame } = PILLAR_ICONS[pillar.key];
              return (
                <details className="home-feature" key={pillar.key}>
                  <summary>
                    <span className={`home-feature-icon ${frame}`} aria-hidden="true"><PillarIcon size={24} /></span>
                    <h3>{pillar.title}</h3>
                    <ChevronDown className="disclosure-chevron" size={18} aria-hidden="true" />
                  </summary>
                  <ul>
                    {pillar.items.map((item) => <li key={item}><Check size={16} aria-hidden="true" />{item}</li>)}
                  </ul>
                </details>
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
            <pre tabIndex={0} role="region" aria-label="Docker Compose"><code>{"git clone https://github.com/es94111/AssetPilot.git\ncd AssetPilot\nAPP_URL=https://your-domain.example docker compose up -d"}</code></pre>
          </div>
        </section>

        <details className="home-tech">
          <summary><h2>{t("public.home.techTitle")}</h2><ChevronDown className="disclosure-chevron" size={18} aria-hidden="true" /></summary>
          <dl className="home-proof">
            {getStats(t).map((stat) => (
              <div key={stat.key}><dt>{stat.label}</dt><dd><strong>{stat.value}</strong><small>{stat.sublabel}</small></dd></div>
            ))}
          </dl>
          <ul>{STACK.map((item) => <li key={item}>{item}</li>)}</ul>
        </details>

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
