import Link from "next/link";
import { EntryPage, EntrySky } from "@/components/public/EntrySky";
import { buttonVariants } from "@/components/ui/button";
import { getTranslator } from "@/lib/i18n/getDictionary";

const SUPPORT_EMAIL = "assetpilot@shao.one";

export function generateMetadata() {
  const t = getTranslator();
  return { title: t("public.accountDeletion.title"), description: t("public.accountDeletion.intro") };
}

export default function AccountDeletionPage() {
  const t = getTranslator();
  const contact = `mailto:${SUPPORT_EMAIL}?subject=${encodeURIComponent(t("public.accountDeletion.mailSubject"))}`;

  return (
    <EntryPage>
      <header className="entry-air entry-band">
        <EntrySky />
        <div className="mx-auto max-w-content px-4 pt-2 tablet:px-8">
          <Link href="/" className="type-row inline-flex min-h-11 items-center gap-2.5 font-semibold" aria-label={`AssetPilot ${t("public.common.backHome")}`}>
            <img src="/logo.svg" alt="" width="32" height="32" className="size-8" />
            AssetPilot
          </Link>
          <h1 className="entry-heading mt-8">{t("public.accountDeletion.title")}</h1>
          <p className="type-row mt-2 max-w-[38em] text-pretty text-sky-text2">{t("public.accountDeletion.intro")}</p>
        </div>
      </header>

      <main className="mx-auto grid w-full max-w-[46rem] gap-5 px-4 pt-5 pb-16 tablet:px-8">
        <section className="grid gap-3 rounded-card bg-surface p-5 shadow-card dark:border dark:border-line">
          <h2 className="type-section">{t("public.accountDeletion.signedInTitle")}</h2>
          <ul className="type-body list-disc space-y-2 ps-5 text-text2">
            <li>{t("public.accountDeletion.webSteps")}</li>
            <li>{t("public.accountDeletion.appSteps")}</li>
          </ul>
          <p className="type-body text-text2">{t("public.accountDeletion.confirm")}</p>
          <Link href="/settings/account" className={buttonVariants({ className: "w-fit max-w-full whitespace-normal text-start" })}>
            {t("public.accountDeletion.openSettings")}
          </Link>
        </section>

        <section className="grid gap-3 rounded-card bg-surface p-5 shadow-card dark:border dark:border-line">
          <h2 className="type-section">{t("public.accountDeletion.signedOutTitle")}</h2>
          <p className="type-body wrap-anywhere text-text2">{t("public.accountDeletion.supportSteps", { email: SUPPORT_EMAIL })}</p>
          <a href={contact} className={buttonVariants({ variant: "outline", className: "w-fit max-w-full whitespace-normal text-start" })}>
            {t("public.accountDeletion.sendRequest")}
          </a>
        </section>

        <section className="grid gap-3 rounded-card bg-surface p-5 shadow-card dark:border dark:border-line">
          <h2 className="type-section">{t("public.accountDeletion.dataTitle")}</h2>
          <p className="type-body text-text2">{t("public.accountDeletion.removedData")}</p>
          <p className="type-body text-text2">{t("public.accountDeletion.retainedData")}</p>
          <Link href="/privacy" className="type-row inline-flex min-h-11 w-fit items-center font-semibold text-accent-text underline-offset-4 hover:underline">
            {t("public.common.privacy")}
          </Link>
        </section>
      </main>
    </EntryPage>
  );
}
