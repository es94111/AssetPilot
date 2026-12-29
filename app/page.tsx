import { ArrowUpRight } from "lucide-react";
import Link from "next/link";
import type { ReactNode } from "react";
import { EntryFlight, EntryPage, EntrySky } from "@/components/public/EntrySky";
import Screens from "@/components/public/Screens";
import { buttonVariants } from "@/components/ui/button";
import { getTranslator } from "@/lib/i18n/getDictionary";

type T = ReturnType<typeof getTranslator>;

const SOURCE = "https://github.com/es94111/AssetPilot";
const CAN = ["canMoney", "canInvoice", "canStock", "canFamily", "canApp"] as const;

/** 已經登入的人由 Go 直接帶到帳本（server/internal/web/site.go）。 */
export default function Home() {
  const t = getTranslator();
  return (
    <EntryPage>
      <main>
        <div className="entry-air entry-hero">
          <EntrySky />
          <header className="mx-auto flex min-h-16 max-w-content flex-wrap items-center gap-x-5 gap-y-1 px-4 py-2 tablet:px-8">
            <Link href="/" className="type-row me-auto inline-flex min-h-11 items-center gap-2.5 font-semibold">
              <img src="/logo.svg" width="36" height="36" alt="" className="size-9" />
              AssetPilot
            </Link>
            <nav aria-label={t("ui.entry.home.nav")} className="type-row hidden gap-x-5 tablet:flex [&_a]:inline-flex [&_a]:min-h-11 [&_a]:items-center [&_a:hover]:underline [&_a]:underline-offset-4">
              <a href="#can">{t("ui.entry.home.can")}</a>
              <a href="#data">{t("ui.entry.home.data")}</a>
              <a href="#begin">{t("ui.entry.home.begin")}</a>
            </nav>
            <Link href="/login" className={buttonVariants({ variant: "outline" })}>{t("ui.entry.home.login")}</Link>
          </header>
          <div className="mx-auto max-w-content px-4 pt-8 tablet:px-8 tablet:pt-14">
            <h1 className="entry-headline"><span className="inline-block">{t("ui.entry.home.title1")}</span><span className="inline-block">{t("ui.entry.home.title2")}</span></h1>
            <p className="entry-lead mt-4 max-w-[34em] text-pretty text-sky-text2">{t("ui.entry.home.lead")}</p>
            <div className="mt-6">
              <Link href="/login" className={buttonVariants({ size: "lg" })}>{t("ui.entry.home.start")}</Link>
            </div>
          </div>
          <EntryFlight />
        </div>

        <div className="entry-shots mx-auto max-w-content px-4 tablet:px-8"><Screens /></div>

        <Section id="can" title={t("ui.entry.home.canTitle")}>
          <Facts t={t} names={CAN} />
        </Section>
        <Section id="data" title={t("ui.entry.home.dataTitle")}>
          <dl><Fact title={t("ui.entry.home.dataMoveTitle")}>{t("ui.entry.home.dataMove")}</Fact></dl>
          <TextLink href="/api-credits">{t("ui.entry.home.dataMore")}</TextLink>
        </Section>

        <Section id="begin" title={t("ui.entry.home.beginTitle")}>
          <h3 className="type-section">{t("ui.entry.home.familyTitle")}</h3>
          <Stops items={[t("ui.entry.home.family1"), t("ui.entry.home.family2"), t("ui.entry.home.family3")]} />
          <TextLink href="/login">{t("ui.entry.home.familyAction")}</TextLink>
        </Section>
      </main>
      <footer className="mx-auto mt-16 w-full max-w-content px-4 pb-6 tablet:px-8">
        <nav aria-label={t("ui.entry.home.footerNav")} className="type-body flex flex-wrap gap-x-6 border-t border-line pt-3 text-text2 [&_a]:inline-flex [&_a]:min-h-11 [&_a]:items-center [&_a:hover]:text-text [&_a:hover]:underline [&_a]:underline-offset-4">
          <Link href="/privacy">{t("public.common.privacy")}</Link>
          <Link href="/terms">{t("public.common.terms")}</Link>
          <Link href="/api-credits">{t("public.common.apiCredits")}</Link>
          <Link href="/account-deletion">{t("ui.entry.home.accountDeletion")}</Link>
          <a href={SOURCE}>{t("ui.entry.home.source")}</a>
        </nav>
      </footer>
    </EntryPage>
  );
}

/** 標題在左、內容在右；手機上下排。 */
function Section({ id, title, children }: { id: string; title: string; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className="mx-auto mt-20 grid max-w-content gap-x-12 gap-y-5 px-4 tablet:mt-24 tablet:px-8 desktop:grid-cols-[18rem_minmax(0,1fr)]">
      <h2 id={id} className="entry-heading scroll-mt-8">{title}</h2>
      <div className="min-w-0">{children}</div>
    </section>
  );
}

function Facts({ t, names }: { t: T; names: readonly string[] }) {
  return <dl>{names.map((name) => <Fact key={name} title={t(`ui.entry.home.${name}Title` as Parameters<T>[0])}>{t(`ui.entry.home.${name}` as Parameters<T>[0])}</Fact>)}</dl>;
}

function Fact({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div className="grid gap-x-8 gap-y-1 border-t border-line py-4 first:border-t-0 first:pt-0 tablet:grid-cols-[9rem_minmax(0,1fr)]">
      <dt className="type-section">{title}</dt>
      <dd className="type-row max-w-[38em] font-normal text-pretty text-text2">{children}</dd>
    </div>
  );
}

/** 一步一步來，用航線的點線串起來。 */
function Stops({ items }: { items: ReactNode[] }) {
  return <ol className="entry-stops mt-4">{items.map((item, index) => <li key={index} className="type-row font-normal">{item}</li>)}</ol>;
}

function TextLink({ href, children }: { href: string; children: ReactNode }) {
  const outside = href.startsWith("http");
  return (
    <a href={href} className="type-row mt-2 inline-flex min-h-12 items-center gap-1 rounded-tag font-semibold text-accent-text underline-offset-4 hover:underline">
      {children}{outside ? <ArrowUpRight aria-hidden="true" className="size-4" /> : " ›"}
    </a>
  );
}
