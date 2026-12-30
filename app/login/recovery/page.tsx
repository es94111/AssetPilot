"use client";

import { client as webauthnClient } from "@passwordless-id/webauthn";
import { Check, CircleAlert } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState, type FormEvent, type ReactNode } from "react";
import { useT } from "@/components/i18n/I18nProvider";
import { EntrySteps, EntryTicketPage, StepTitle, TicketPart } from "@/components/public/EntryFrame";
import { loadLoginConfig } from "@/components/public/loginConfig";
import { LoginProblemNote, ProblemNote } from "@/components/public/Problem";
import { useTurnstile } from "@/components/public/useTurnstile";
import { Button, buttonVariants } from "@/components/ui/button";
import { Field } from "@/components/ui/Field";
import { useApiData } from "@/hooks/useApiData";
import { notifyOfflineQueueLogout } from "@/lib/clientOfflineQueue";
import { LoginResponseError, passkeyBlocker, passkeyProblem, readReply, type LoginProblem } from "@/lib/loginProblem";

type Step = "verify" | "register" | "done";
type Failure = { kind: "expired" | "used" | "cancelled" | "failed" | "unsure" } | { kind: "known"; problem: LoginProblem };
interface Handled { passkeys: number; tokens: number; connections: number; webhooks: number; pushes: number; google: boolean; apple: boolean; admin: boolean }

/** 伺服器用這些狀態碼回應時，復原碼一定還沒有用掉。 */
const EXPIRED = 401, USED = 409;

export default function RecoveryPage() {
  const { t } = useT();
  const router = useRouter();
  const [step, setStep] = useState<Step>("verify");
  const [moved, setMoved] = useState(false);
  const [email, setEmail] = useState("");
  const [code, setCode] = useState("");
  const [codeError, setCodeError] = useState("");
  const [deviceName, setDeviceName] = useState("");
  const [removeOthers, setRemoveOthers] = useState(true);
  const [busy, setBusy] = useState(false);
  const [interactive, setInteractive] = useState(false);
  const [failure, setFailure] = useState<Failure | null>(null);
  const [handled, setHandled] = useState<Handled | null>(null);
  const { data: config } = useApiData(loadLoginConfig);
  const human = useTurnstile(step === "verify" ? config?.turnstileSiteKey ?? null : null,
    () => setFailure((now) => (now?.kind === "known" && now.problem.name === "human" ? null : now)));

  // 網頁還沒接手前按下送出，瀏覽器會把信箱和復原碼放進網址。
  useEffect(() => setInteractive(true), []);

  const known = (problem: LoginProblem) => setFailure({ kind: "known", problem });
  function go(next: Step) {
    setMoved(true);
    setStep(next);
  }

  async function handleVerify(event: FormEvent) {
    event.preventDefault();
    setFailure(null);
    setCodeError("");
    if (!human.ready) {
      human.reveal();
      return known({ name: human.blocked ? "humanDown" : "human" });
    }
    setBusy(true);
    try {
      await readReply(await fetch("/api/auth/recovery/verify", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, code, turnstileToken: human.token }),
      }));
      setCode("");
      go("register");
    } catch (error) {
      if (error instanceof LoginResponseError && error.status === 401) setCodeError(t("ui.entry.recovery.wrong"));
      else {
        const problem = passkeyProblem(error);
        if (problem.name === "passkey") setFailure({ kind: "failed" });
        else known(problem);
      }
      human.reset();
    } finally {
      setBusy(false);
    }
  }

  function leave(path: string) {
    router.replace(path);
    router.refresh();
  }

  async function handleRegister(event: FormEvent) {
    event.preventDefault();
    setFailure(null);
    const blocker = passkeyBlocker(window);
    if (blocker) return known(blocker);
    setBusy(true);
    let sent = false;
    try {
      const { key, challenge, user } = await readReply<{ key: string; challenge: string; user: { id: string; name: string; displayName: string } }>(
        await fetch("/api/auth/recovery/challenge", { cache: "no-store" }),
      );
      const registration = await webauthnClient.register({ challenge, user, userVerification: "required", discoverable: "preferred", timeout: 60000 });
      sent = true;
      const response = await fetch("/api/auth/recovery/complete", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ registration, challengeKey: key, deviceName: deviceName.trim(), removeOtherPasskeys: removeOthers }),
      });
      if (!response.ok) await readReply(response);
      notifyOfflineQueueLogout();
      // 已經登入成功，讀不到筆數時照常往下走。
      const result = await response.json().catch(() => ({}));
      setHandled({
        passkeys: Number(result.removedPasskeys) || 0,
        tokens: Number(result.revokedApiTokens) || 0,
        connections: Number(result.revokedAiConnections) || 0,
        webhooks: Number(result.disabledWebhooks) || 0,
        pushes: Number(result.removedPushSubscriptions) || 0,
        google: result.unlinkedGoogle === true,
        apple: result.unlinkedApple === true,
        admin: result.user?.isSuperAdmin === true,
      });
      go("done");
    } catch (error) {
      failRegister(error, sent);
    } finally {
      setBusy(false);
    }
  }

  function failRegister(error: unknown, sent: boolean) {
    const status = error instanceof LoginResponseError ? error.status : 0;
    if (status === EXPIRED || status === USED) {
      go("verify");
      return setFailure({ kind: status === EXPIRED ? "expired" : "used" });
    }
    // 送出之後斷線或伺服器出錯時，復原可能已經生效。
    if (sent && (!status || status >= 500)) return setFailure({ kind: "unsure" });
    const problem = passkeyProblem(error);
    if (problem.name === "passkeyCancelled" || problem.name === "passkeyTimeout") setFailure({ kind: "cancelled" });
    else if (["passkey", "passkeyRejected", "passkeyExpired"].includes(problem.name) && !problem.title) setFailure({ kind: "failed" });
    else known(problem);
  }

  const note = failure && (failure.kind === "known"
    ? <LoginProblemNote problem={failure.problem} />
    : (
      <ProblemNote title={t(`ui.entry.recovery.${failure.kind}Title`)} hint={t(`ui.entry.recovery.${failure.kind}Hint`)}>
        {failure.kind === "unsure" && <Link href="/login" className={buttonVariants({ variant: "outline" })}>{t("ui.entry.recovery.tryLogin")}</Link>}
      </ProblemNote>
    ));

  if (step === "done" && handled) return <EntryTicketPage><Done handled={handled} leave={leave} /></EntryTicketPage>;

  return (
    <EntryTicketPage>
      <EntrySteps name={t("ui.entry.recovery.title")} step={step === "verify" ? 1 : 2} total={2} />
      {step === "verify" ? (
        <TicketPart className="p-6">
          <form className="flex flex-col gap-4" onSubmit={handleVerify}>
            <div>
              <StepTitle key={step} focus={moved}>{t("ui.entry.recovery.codeTitle")}</StepTitle>
              <p className="type-body mt-1.5 text-text2">{t("ui.entry.recovery.codeBody")}</p>
            </div>
            {note}
            <Field label={t("ui.entry.recovery.email")} type="email" required autoComplete="username" value={email} onChange={(e) => setEmail(e.target.value)} />
            <Field
              label={t("ui.entry.recovery.code")} hint={t("ui.entry.recovery.codeHint")} error={codeError}
              type="text" required autoComplete="off" autoCapitalize="characters" spellCheck={false} inputClassName="tabular-nums" value={code} onChange={(e) => setCode(e.target.value)}
            />
            {human.widget}
            <Button type="submit" size="lg" loading={busy} disabled={!interactive}>{t("ui.entry.recovery.check")}</Button>
          </form>
          <Link href="/login" className={buttonVariants({ variant: "ghost", className: "mt-2 w-full" })}>{t("ui.entry.toLogin")}</Link>
        </TicketPart>
      ) : (
        <TicketPart className="p-6">
          <form className="flex flex-col gap-4" onSubmit={handleRegister}>
            <div>
              <StepTitle key={step}>{t("ui.entry.recovery.registerTitle")}</StepTitle>
              <p className="type-body mt-1.5 text-text2">{t("ui.entry.recovery.registerBody")}</p>
            </div>
            <Field
              label={t("ui.entry.recovery.device")} hint={t("ui.entry.recovery.deviceHint")} optional
              type="text" maxLength={60} value={deviceName} onChange={(e) => setDeviceName(e.target.value)} disabled={busy}
            />
            <label className="flex cursor-pointer items-start gap-3 rounded-control border border-line-strong px-3.5 py-3">
              <input type="checkbox" checked={removeOthers} disabled={busy} onChange={(e) => setRemoveOthers(e.target.checked)} className="mt-0.5 size-5 shrink-0" />
              <span>
                <span className="type-row block">{t("ui.entry.recovery.removeOthers")}</span>
                <span className="type-sub block text-text2">{t("ui.entry.recovery.removeOthersHint")}</span>
              </span>
            </label>
            <div>
              <h2 className="type-row font-semibold">{t("ui.entry.recovery.effectsTitle")}</h2>
              <ul className="type-body mt-1.5 list-disc space-y-1 ps-5 text-text2">
                <li>{t("ui.entry.recovery.effectDevices")}</li>
                <li>{t("ui.entry.recovery.effectLinks")}</li>
                <li>{t("ui.entry.recovery.effectCodes")}</li>
                <li>{t("ui.entry.recovery.effectMoney")}</li>
              </ul>
            </div>
            {note}
            <Button type="submit" size="lg" className="h-auto whitespace-normal" loading={busy}>{t("ui.entry.recovery.register")}</Button>
            {busy && <p className="type-body text-center text-text2" role="status">{t("ui.entry.recovery.registering")}</p>}
          </form>
          <Link href="/login" className={buttonVariants({ variant: "ghost", className: "mt-2 w-full" })}>{t("ui.entry.toLogin")}</Link>
        </TicketPart>
      )}
    </EntryTicketPage>
  );
}

/** 列出這次處理了哪些，並請他產生新的復原碼：舊的那批已經全部失效。 */
function Done({ handled, leave }: { handled: Handled; leave: (path: string) => void }) {
  const { t } = useT();
  const link = (href: string, label: string) => (
    <button type="button" onClick={() => leave(href)} className="type-body -my-1.5 inline-flex min-h-11 items-center font-semibold text-accent-text hover:underline hover:underline-offset-4">{label} ›</button>
  );
  const items: { key: string; text: string; more?: ReactNode; action?: ReactNode; warn?: boolean }[] = [
    { key: "devices", text: t("ui.entry.recovery.doneDevices") },
    ...(handled.passkeys ? [{ key: "passkeys", text: t("ui.entry.recovery.donePasskeys", { count: handled.passkeys }) }] : []),
    ...(handled.google ? [{ key: "google", text: t("ui.entry.recovery.doneGoogle"), more: t("ui.entry.recovery.doneGoogleHint") }] : []),
    ...(handled.apple ? [{ key: "apple", text: t("ui.entry.recovery.doneApple"), more: t("ui.entry.recovery.doneAppleHint") }] : []),
    ...(handled.tokens ? [{ key: "tokens", text: t("ui.entry.recovery.doneTokens", { count: handled.tokens }), action: link("/settings/api-integration", t("ui.shell.tabs.api")) }] : []),
    ...(handled.connections ? [{ key: "connections", text: t("ui.entry.recovery.doneConnections", { count: handled.connections }), action: link("/settings/mcp", t("ui.shell.tabs.ai")) }] : []),
    ...(handled.webhooks ? [{ key: "webhooks", text: t("ui.entry.recovery.doneWebhooks", { count: handled.webhooks }), more: t("ui.entry.recovery.doneWebhooksHint"), action: link("/settings/api-integration", t("ui.shell.tabs.api")) }] : []),
    ...(handled.pushes ? [{ key: "pushes", text: t("ui.entry.recovery.donePushes", { count: handled.pushes }), action: link("/settings/notifications", t("ui.shell.tabs.notifications")) }] : []),
    { key: "codes", text: t("ui.entry.recovery.doneCodes") },
    // 先前拿到帳號的人可能改過這些全站設定，復原不會自動還原。
    ...(handled.admin ? [{ key: "admin", warn: true, text: t("ui.entry.recovery.doneAdmin"), action: link("/settings/admin", t("ui.shell.tabs.admin")) }] : []),
  ];
  return (
    <>
      <TicketPart className="p-6">
        <StepTitle>{t("ui.entry.recovery.doneTitle")}</StepTitle>
        <p className="type-body mt-1.5 text-text2">{t("ui.entry.recovery.doneBody")}</p>
        <ul className="mt-3 divide-y divide-line">
          {items.map(({ key, text, more, action, warn }) => (
            <li key={key} className="flex gap-3 py-2.5">
              {warn ? <CircleAlert aria-hidden="true" className="mt-0.5 size-5 shrink-0 text-warn" /> : <Check aria-hidden="true" className="mt-0.5 size-5 shrink-0 text-text2" />}
              <div className="min-w-0"><p className="type-row">{text}</p>{more && <p className="type-body text-text2">{more}</p>}{action}</div>
            </li>
          ))}
        </ul>
      </TicketPart>
      <TicketPart className="flex flex-col gap-3 p-6">
        <Button type="button" size="lg" onClick={() => leave("/settings/account?open=security")}>{t("ui.entry.recovery.newCodes")}</Button>
        <Button type="button" size="lg" variant="outline" onClick={() => leave("/dashboard")}>{t("ui.entry.recovery.goHome")}</Button>
      </TicketPart>
    </>
  );
}
