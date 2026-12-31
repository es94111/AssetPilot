"use client";

import { ChevronDown, ExternalLink, Fingerprint } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import Script from "next/script";
import { useEffect, useState } from "react";
import type { InvitePreview } from "@/components/features/ledgers/invites/model";
import { inviteToken } from "@/components/features/ledgers/manage/model";
import { useT } from "@/components/i18n/I18nProvider";
import { EntryFooter } from "@/components/public/EntryFrame";
import { EntryFlight, EntryPage, EntrySky } from "@/components/public/EntrySky";
import { AppleButton } from "@/components/public/AppleButton";
import { GoogleMark } from "@/components/public/GoogleMark";
import { loadLoginConfig } from "@/components/public/loginConfig";
import { LoginProblemNote, ProblemNote } from "@/components/public/Problem";
import { useTurnstile } from "@/components/public/useTurnstile";
import { Button, buttonVariants } from "@/components/ui/button";
import { useApiData } from "@/hooks/useApiData";
import { appleAuthorizeURL } from "@/lib/appleWebLogin";
import { notifyOfflineQueueLogout, setOfflineQueueUser } from "@/lib/clientOfflineQueue";
import { GOOGLE_SCRIPT, requestGoogleCode } from "@/lib/googleCodeClient";
import { externalBrowserUrl, inAppBrowser } from "@/lib/inAppBrowser";
import { appleCallbackProblem, appleProblem, googleProblem, PASSKEY_TIMEOUT, passkeyBlocker, passkeyProblem, readReply, type LoginProblem, type ProblemName } from "@/lib/loginProblem";
import { safeOAuthReturnTo } from "@/lib/loginReturn";
import { arrive } from "@/lib/motion";

const returnTo = () => safeOAuthReturnTo(new URLSearchParams(window.location.search).get("returnTo"));

/** 從網頁信箱、通訊軟體或 Apple 的登入頁來的，不是站內轉過來。站內轉來的一定是登入真的失效。 */
function fromOutside() {
  try {
    return new URL(document.referrer).origin !== window.location.origin;
  } catch {
    return true; // 沒有帶來源
  }
}

/** 自動帶走以前先記一次。十秒內已經帶過三次，代表那一頁不認得這次登入，留在登入頁，不要一直來回跳。 */
function mayForward() {
  try {
    const recent = (JSON.parse(sessionStorage.getItem(FORWARDED) ?? "[]") as number[]).filter((at) => Date.now() - at < 10_000);
    if (recent.length >= 3) return false;
    sessionStorage.setItem(FORWARDED, JSON.stringify([...recent, Date.now()]));
  } catch { /* 不能儲存時，只靠來源判斷 */ }
  return true;
}
const FORWARDED = "assetpilot:login:forwarded";

/** 為什麼要登入：打開邀請、連接 AI 工具，或是做重要的設定以前再登入一次。 */
function reasonOf(target: string) {
  if (!target) return "line" as const;
  if (target.startsWith("/oauth/authorize")) return "tool" as const;
  // 信裡的連結是 invite=…，擁有者自己傳的是 invited=1。
  if (target.startsWith("/settings/ledgers")) return /[?&](invite=|invited=1)/.test(target) ? "invite" as const : "line" as const;
  return "again" as const;
}

/** 信箱不能註冊。從邀請來的人，下一步要請網站管理員開放，不是換一個信箱。 */
const NOT_ALLOWED: readonly ProblemName[] = ["emailNotAllowed", "registrationClosed", "appleRegistrationUnavailable"];

export default function LoginClient() {
  const router = useRouter();
  const { t } = useT();
  const [problem, setProblem] = useState<LoginProblem | null>(null);
  const [interactive, setInteractive] = useState(false);
  const [reason, setReason] = useState<ReturnType<typeof reasonOf>>("line");
  /** 信裡的邀請要用哪個信箱登入。null 是沒有權杖，或讀不到。 */
  const [invite, setInvite] = useState<InvitePreview | "reading" | null>(null);
  /** 已經登入，只是要再登入一次。 */
  const [renewing, setRenewing] = useState(false);
  /** 在 LINE 這些 App 裡面打開。url 是改用手機瀏覽器打開的網址，沒有就要請使用者自己從選單打開。 */
  const [inApp, setInApp] = useState<{ line: boolean; url: string | null } | null>(null);
  const [googleScriptSettled, setGoogleScriptSettled] = useState(false);
  const [busy, setBusy] = useState<"apple" | "google" | "passkey" | null>(null);
  const { data: config, error: configError, loading: configLoading, reload: reloadConfig } = useApiData(loadLoginConfig);
  const googleClientId = config?.googleClientId ?? null;
  const googleEnabled = Boolean(googleClientId && config?.googleCodeFlow);
  const appleEnabled = config?.appleWebEnabled === true;
  const human = useTurnstile(config?.turnstileSiteKey ?? null, () => setProblem((now) => (now?.name === "human" ? null : now)));

  function enterApp() {
    // 其他分頁可能還綁著前一位使用者，先通知停用，再由新頁面確認身分後重新綁定。
    notifyOfflineQueueLogout();
    arrive(() => { router.push(returnTo() || "/dashboard"); router.refresh(); });
  }

  // 站內轉到登入頁時不會重新載入網頁，前一位使用者的離線佇列仍綁在記憶體裡。
  useEffect(() => setOfflineQueueUser(null, { broadcast: false }), []);

  useEffect(() => {
    const controller = new AbortController();
    setInteractive(true);
    setReason(reasonOf(returnTo()));
    setRenewing(new URLSearchParams(window.location.search).get("renew") === "1");
    // 網頁是預先產生的，要等瀏覽器接手才知道是哪一種，不能直接在畫面裡判斷。
    const app = inAppBrowser(navigator.userAgent);
    if (app) setInApp({ line: app === "line", url: app === "line" ? externalBrowserUrl(window.location.href) : null });
    const url = new URL(window.location.href);
    const appleError = url.searchParams.get("appleError");
    if (appleError) {
      setProblem(appleCallbackProblem(appleError));
      url.searchParams.delete("appleError");
      window.history.replaceState(window.history.state, "", url);
    }
    fetch("/api/setup/status", { cache: "no-store", signal: controller.signal })
      .then((r) => r.json())
      .then((s) => { if (s?.required && !controller.signal.aborted) router.replace("/setup"); })
      .catch(() => {});
    return () => controller.abort();
  }, [router]);

  // 登入 Cookie 是 SameSite=Strict，從別的網站點連結進來時瀏覽器不會帶上，伺服器以為還沒登入，
  // 才轉到這裡。由站內再問一次就帶得到：已經登入的人直接去要去的地方，不用再登入一次。
  useEffect(() => {
    const query = new URLSearchParams(window.location.search);
    if (!fromOutside() || query.get("renew") === "1") return;
    const controller = new AbortController();
    fetch("/api/auth/me", { cache: "no-store", signal: controller.signal })
      .then((r) => { if (r.ok && !controller.signal.aborted && mayForward()) router.replace(returnTo() || "/dashboard"); })
      .catch(() => {});
    return () => controller.abort();
  }, [router]);

  // 最常出錯的是登入別的信箱，所以先說要用哪一個。邀請的人和帳本名稱是別人自己取的，不能出現在還沒登入的頁面。
  useEffect(() => {
    const target = returnTo();
    const { token } = inviteToken(reasonOf(target) === "invite" ? new URLSearchParams(target.split("?")[1]).get("invite") ?? "" : "");
    if (!token) return;
    const controller = new AbortController();
    setInvite("reading");
    fetch("/api/ledgers/invitations/preview", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ token }), signal: controller.signal })
      .then((r) => readReply<InvitePreview>(r))
      .then(setInvite, () => { if (!controller.signal.aborted) setInvite(null); });
    return () => controller.abort();
  }, []);

  function start() {
    setProblem(null);
    if (human.ready) return true;
    setProblem({ name: human.blocked ? "humanDown" : "human" });
    human.reveal();
    return false;
  }

  async function handleAppleLogin() {
    if (!start()) return;
    setBusy("apple");
    try {
      const renew = new URLSearchParams(window.location.search).get("renew") === "1";
      const { url } = await readReply<{ url: string }>(await fetch("/api/auth/apple/start", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ returnTo: returnTo(), turnstileToken: human.token, renew: renew || undefined }),
      }));
      const target = appleAuthorizeURL(url);
      notifyOfflineQueueLogout();
      window.location.assign(target);
    } catch (error) {
      setProblem(appleProblem(error));
    } finally {
      setBusy(null);
      human.reset();
    }
  }

  async function handleGoogleLogin() {
    if (!start()) return;
    if (!googleClientId) return setProblem({ name: "googleSetup" });
    setBusy("google");
    try {
      const google = await requestGoogleCode(googleClientId, t);
      await readReply(await fetch("/api/auth/google", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ...google, turnstileToken: human.token }),
      }));
      enterApp();
    } catch (error) {
      setProblem(googleProblem(error));
    } finally {
      setBusy(null);
      human.reset();
    }
  }

  async function handlePasskeyLogin() {
    if (!start()) return;
    const blocker = passkeyBlocker(window);
    if (blocker) return setProblem(blocker);
    setBusy("passkey");
    let asked = 0;
    try {
      const [{ client: webauthnClient }, issued] = await Promise.all([
        import("@passwordless-id/webauthn"),
        fetch("/api/auth/passkey/challenge", { cache: "no-store" }).then((response) => readReply<{ key: string; challenge: string }>(response)),
      ]);
      asked = Date.now();
      const authentication = await webauthnClient.authenticate({ challenge: issued.challenge, userVerification: "required", timeout: PASSKEY_TIMEOUT });
      await readReply(await fetch("/api/auth/passkey/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ authentication, challengeKey: issued.key, turnstileToken: human.token }),
      }));
      enterApp();
    } catch (error) {
      setProblem(passkeyProblem(error, asked ? Date.now() - asked : 0));
    } finally {
      setBusy(null);
      human.reset();
    }
  }

  const settleGoogle = () => setGoogleScriptSettled(true);
  const known = invite === "reading" ? null : invite;
  // 註冊名單優先於公開註冊：開著名單時，不在名單上的人登入不會建立帳號。有邀請時，伺服器說得出這個信箱行不行。
  const open = config?.publicRegistration === true && !config.allowlistEnabled && config.oauthRegistrationEnabled !== false;
  const canRegister = (googleEnabled || appleEnabled) && (known ? known.canRegister : open);
  // 看邀請以前要先證明信箱是本人的，只有 Google 和 Apple 證明得了，用 Passkey 登入會回到原本的說明。
  const proving = renewing && reason === "invite" && (configLoading || googleEnabled || appleEnabled);
  const refused = problem !== null && NOT_ALLOWED.includes(problem.name);
  const firstTime = !config ? null : canRegister ? "firstOpen" : (!googleEnabled && !appleEnabled) || config.oauthRegistrationEnabled === false ? "firstClosed" : "firstList";

  return (
    <EntryPage>
      {googleEnabled && <Script src={GOOGLE_SCRIPT} strategy="afterInteractive" onLoad={settleGoogle} onReady={settleGoogle} onError={settleGoogle} />}
      <main className="entry-air entry-full">
        <EntrySky />
        <div className="mx-auto flex w-full max-w-[22.5rem] flex-1 flex-col justify-center px-5 pt-10 pb-4 text-center">
          <Link href="/" className="entry-mark mx-auto rounded-card" aria-label={t("ui.entry.about")}>
            <img src="/logo.svg" alt="" width="104" height="104" className="size-26" />
          </Link>
          <h1 className="type-title mt-4">AssetPilot</h1>
          <p className="type-row mt-1 text-sky-text2">{t(`ui.entry.login.${reason}`)}</p>
          {reason === "invite" && (
            // 還在讀時留著同樣的高度，下面的按鈕才不會跳一下。
            <p className="type-row mt-1 min-h-6 font-semibold text-pretty [overflow-wrap:anywhere]">
              {known ? t("ui.entry.login.inviteAs", { email: known.emailHint }) : invite !== "reading" && t("ui.entry.login.inviteAny")}
            </p>
          )}

          <div className="mt-7 flex flex-col gap-3">
            {inApp && <InAppNote {...inApp} invite={reason === "invite"} />}
            {human.widget}
            {problem && <LoginProblemNote problem={problem} hint={reason === "invite" && refused ? t("ui.entry.login.inviteNotAllowed") : undefined} />}
            {!proving && (
              <Button type="button" size="lg" variant={inApp?.url ? "outline" : "default"} className="px-3 whitespace-normal" onClick={handlePasskeyLogin} loading={busy === "passkey"} disabled={!interactive || configLoading || (busy !== null && busy !== "passkey")}>
                <Fingerprint aria-hidden="true" />
                {t("auth.passkeyButton")}
              </Button>
            )}
            {configLoading && !config && <div className="h-13 rounded-control bg-surface opacity-50" role="status" aria-busy="true" aria-label={t("common.loading")} />}
            {appleEnabled && (
              <AppleButton type="button" size="lg" onClick={handleAppleLogin} loading={busy === "apple"} disabled={!interactive || (busy !== null && busy !== "apple")}>
                {t("auth.appleButton")}
              </AppleButton>
            )}
            {googleEnabled && (
              <Button type="button" size="lg" variant="outline" className="px-3 whitespace-normal" onClick={handleGoogleLogin} loading={busy === "google"} disabled={!interactive || !googleScriptSettled || (busy !== null && busy !== "google")}>
                <GoogleMark />
                {t("auth.googleButton")}
              </Button>
            )}
            {busy && <p className="type-body text-sky-text2" role="status">{t(busy === "apple" ? "ui.entry.login.appleWaiting" : busy === "google" ? "ui.entry.login.googleWaiting" : "ui.entry.login.passkeyWaiting")}</p>}
            {config && !googleEnabled && !appleEnabled && <p className="type-body text-balance text-sky-text2">{t("ui.entry.login.noGoogle")}</p>}
            {Boolean(configError) && (
              <ProblemNote title={t("ui.entry.login.configTitle")} hint={t("ui.entry.login.configHint")}>
                <Button type="button" variant="outline" onClick={reloadConfig}>{t("ui.core.tryAgain")}</Button>
              </ProblemNote>
            )}
          </div>
          {reason === "invite" && config && invite !== "reading" && canRegister && !refused && !renewing && (
            <p className="type-body mt-4 text-balance text-sky-text2">{t(appleEnabled ? "ui.entry.login.inviteFirst" : "ui.entry.login.firstOpen")}</p>
          )}
          <Stuck firstTime={firstTime} />
        </div>
        <EntryFlight />
      </main>
      <EntryFooter note={t("ui.entry.place")} />
    </EntryPage>
  );
}

/** 在 LINE 或別的 App 裡面打開：Google 不讓人在裡面登入，先說怎麼換成手機的瀏覽器。底色不透明，文字顏色要自己指定。 */
function InAppNote({ line, url, invite }: { line: boolean; url: string | null; invite: boolean }) {
  const { t } = useT();
  return (
    <div className="entry-paper flex gap-2.5 rounded-control border border-line bg-surface px-3.5 py-3 text-start text-text" data-in-app={line ? "line" : "other"}>
      <ExternalLink aria-hidden="true" strokeWidth={1.75} className="mt-0.5 size-5 shrink-0 text-text2" />
      <div className="min-w-0 flex-1">
        <p className="type-row font-semibold">{t(line ? "ui.entry.inApp.lineTitle" : "ui.entry.inApp.otherTitle")}</p>
        <p className="type-body mt-0.5 text-pretty text-text2">{url
          ? t(invite ? "ui.entry.inApp.lineHint" : "ui.entry.inApp.linePlain")
          : t(invite ? "ui.entry.inApp.otherHint" : "ui.entry.inApp.otherPlain")}</p>
        {url && <a href={url} className={`${buttonVariants()} mt-2.5`}>{t("ui.entry.inApp.open")}</a>}
      </div>
    </div>
  );
}

function Stuck({ firstTime }: { firstTime: "firstOpen" | "firstList" | "firstClosed" | null }) {
  const { t } = useT();
  return (
    <details className="group/stuck mt-3">
      <summary className="type-row mx-auto flex min-h-12 w-fit cursor-pointer list-none items-center gap-1 rounded-control px-3 [&::-webkit-details-marker]:hidden">
        {t("ui.entry.login.stuck")}
        <ChevronDown aria-hidden="true" className="size-4 transition-transform duration-[var(--m-expand)] group-open/stuck:rotate-180" />
      </summary>
      <div className="entry-paper type-body mt-1 rounded-card bg-surface px-4 text-start text-text2 shadow-card dark:border dark:border-line forced-colors:border">
        <Link href="/login/recovery" className="block border-b border-line py-3.5 text-text hover:underline hover:underline-offset-4">
          <span className="type-row block text-accent-text">{t("ui.entry.login.recoverTitle")} ›</span>
          <span className="text-text2">{t("ui.entry.login.recoverHint")}</span>
        </Link>
        <dl className="divide-y divide-line [&_dt]:type-row [&_dt]:text-text [&>div]:py-3.5">
          {firstTime && <div><dt>{t("ui.entry.login.firstTitle")}</dt><dd>{t(`ui.entry.login.${firstTime}`)}</dd></div>}
          <div><dt>{t("ui.entry.login.passkeyTitle")}</dt><dd>{t("ui.entry.login.passkeyHint")}</dd></div>
        </dl>
      </div>
    </details>
  );
}
