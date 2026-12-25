"use client";

import { client as webauthnClient } from "@passwordless-id/webauthn";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState, type FormEvent } from "react";
import { useT } from "@/components/i18n/I18nProvider";
import { EntrySteps, EntryTicketPage, StepTitle, TicketPart } from "@/components/public/EntryFrame";
import { LoginProblemNote, ProblemNote } from "@/components/public/Problem";
import { Button, buttonVariants } from "@/components/ui/button";
import { Field } from "@/components/ui/Field";
import { Skeleton } from "@/components/ui/Skeleton";
import { useApiData } from "@/hooks/useApiData";
import { LoginResponseError, passkeyBlocker, passkeyProblem, readReply, type LoginProblem } from "@/lib/loginProblem";

interface SetupStatus { required: boolean; tokenActive: boolean }
type Step = "token" | "who" | "passkey" | "done";
const STEPS: Step[] = ["token", "who", "passkey"];

/** 取消或失敗時什麼都還沒建立；送出後沒收到回應，可能已經建立了。 */
type Failure = { kind: "cancelled" | "failed" | "unsure" } | { kind: "known"; problem: LoginProblem };

const loadStatus = async (): Promise<SetupStatus> => readReply(await fetch("/api/setup/status", { cache: "no-store" }));

export default function SetupPage() {
  const { t } = useT();
  const router = useRouter();
  const { data: status, error: statusError, reload } = useApiData(useCallback(loadStatus, []));
  const [step, setStep] = useState<Step>("token");
  const [moved, setMoved] = useState(false);
  const [token, setToken] = useState("");
  const [tokenError, setTokenError] = useState("");
  const [email, setEmail] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [whoErrors, setWhoErrors] = useState<{ email?: string; name?: string }>({});
  const [deviceName, setDeviceName] = useState("");
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<Failure | null>(null);

  // 正在建立時不小心關掉分頁，瀏覽器先問一聲。
  useEffect(() => {
    if (!busy) return;
    const ask = (event: BeforeUnloadEvent) => event.preventDefault();
    window.addEventListener("beforeunload", ask);
    return () => window.removeEventListener("beforeunload", ask);
  }, [busy]);

  function go(next: Step) {
    setFailure(null);
    setMoved(true);
    setStep(next);
  }

  function leave(path: string) {
    router.replace(path);
    router.refresh();
  }

  function submitToken(event: FormEvent) {
    event.preventDefault();
    if (!token.trim()) return setTokenError(t("ui.entry.setup.tokenMissing"));
    setTokenError("");
    go("who");
  }

  function submitWho(event: FormEvent) {
    event.preventDefault();
    const errors = {
      email: /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim()) ? undefined : t("ui.entry.setup.emailError"),
      name: displayName.trim() ? undefined : t("ui.entry.setup.nameError"),
    };
    setWhoErrors(errors);
    if (!errors.email && !errors.name) go("passkey");
  }

  async function submitPasskey(event: FormEvent) {
    event.preventDefault();
    setFailure(null);
    const blocker = passkeyBlocker(window);
    if (blocker) return setFailure({ kind: "known", problem: blocker });
    setBusy(true);
    let sent = false;
    try {
      const { key, challenge, user } = await readReply<{ key: string; challenge: string; user: { id: string; name: string; displayName: string } }>(
        await fetch("/api/setup/passkey/challenge", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ token: token.trim(), email, displayName }),
        }),
      );
      const registration = await webauthnClient.register({ challenge, user, userVerification: "required", discoverable: "preferred", timeout: 60000 });
      sent = true;
      await readReply(await fetch("/api/setup/passkey/register", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ token: token.trim(), registration, challengeKey: key, email, displayName, deviceName: deviceName.trim() }),
      }));
      setToken("");
      go("done");
    } catch (error) {
      fail(error, sent);
    } finally {
      setBusy(false);
    }
  }

  function fail(error: unknown, sent: boolean) {
    const status = error instanceof LoginResponseError ? error.status : 0;
    // 憑證不對，回到第一步重新貼。
    if (status === 401) {
      go("token");
      return setTokenError(t("ui.entry.setup.tokenWrong"));
    }
    // 別人剛好先完成了，重新讀一次狀態就會顯示已經設定好。
    if (status === 404 || status === 409) return reload();
    if (status === 429) return setFailure({ kind: "known", problem: { name: "tooMany" } });
    if (status === 400 && !sent && error instanceof Error && error.message) {
      go("who");
      return setWhoErrors({ [error.message.includes("名稱") ? "name" : "email"]: error.message });
    }
    if (sent) return setFailure({ kind: !status || status >= 500 ? "unsure" : "failed" });
    if (status) return setFailure(status >= 500 ? { kind: "known", problem: { name: "server" } } : { kind: "failed" });
    const { name } = passkeyProblem(error);
    setFailure(name === "passkeyCancelled" ? { kind: "cancelled" } : name === "passkey" ? { kind: "failed" } : { kind: "known", problem: { name } });
  }

  if (!status) {
    return (
      <EntryTicketPage>
        <TicketPart className="p-6">
          <StepTitle focus={false}>{t("ui.entry.setup.title")}</StepTitle>
          {statusError ? (
            <ProblemNote className="mt-4" title={t(`ui.entry.problem.${statusError instanceof TypeError ? "network" : "server"}.title`)} hint={t("ui.entry.setup.statusHint")}>
              <Button type="button" variant="outline" onClick={reload}>{t("ui.core.tryAgain")}</Button>
            </ProblemNote>
          ) : (
            <div className="mt-4 space-y-3" role="status" aria-busy="true"><span className="sr-only">{t("ui.entry.setup.loading")}</span><Skeleton className="h-5" /><Skeleton className="h-12" /></div>
          )}
        </TicketPart>
      </EntryTicketPage>
    );
  }

  if (!status.required && step !== "done") {
    return (
      <EntryTicketPage>
        <TicketPart className="p-6">
          <StepTitle focus={false}>{t("ui.entry.setup.closedTitle")}</StepTitle>
          <p className="type-body mt-2 text-text2">{t("ui.entry.setup.closedBody")}</p>
          <Link href="/login" className={buttonVariants({ size: "lg", className: "mt-5 w-full" })}>{t("ui.entry.home.login")}</Link>
        </TicketPart>
      </EntryTicketPage>
    );
  }

  if (step === "done") {
    return (
      <EntryTicketPage>
        <TicketPart className="p-6 text-center">
          <img src="/logo.svg" alt="" width="88" height="88" className="entry-mark mx-auto size-22" />
          <StepTitle className="mt-4">{t("ui.entry.setup.doneTitle")}</StepTitle>
          <p className="type-body mt-2 text-text2">{t("ui.entry.setup.doneBody")}</p>
        </TicketPart>
        <TicketPart className="flex flex-col gap-3 p-6">
          <Button type="button" size="lg" onClick={() => leave("/settings/account?open=security")}>{t("ui.entry.setup.saveCodes")}</Button>
          <Button type="button" size="lg" variant="outline" onClick={() => leave("/dashboard")}>{t("ui.entry.setup.start")}</Button>
        </TicketPart>
      </EntryTicketPage>
    );
  }

  const back = (to: Step) => <Button type="button" variant="ghost" size="lg" onClick={() => go(to)} disabled={busy}>{t("ui.entry.back")}</Button>;
  return (
    <EntryTicketPage>
      <EntrySteps name={t("ui.entry.setup.title")} step={STEPS.indexOf(step) + 1} total={STEPS.length} />
      {step === "token" && (
        <TicketPart className="p-6">
          <form className="flex flex-col gap-4" onSubmit={submitToken} noValidate>
            <StepTitle key={step} focus={moved}>{t("ui.entry.setup.tokenTitle")}</StepTitle>
            {!status.tokenActive && (
              <div className="rounded-control bg-warn-soft px-3.5 py-3">
                <p className="type-row font-semibold">{t("ui.entry.setup.tokenExpiredTitle")}</p>
                <p className="type-body mt-0.5">{t("ui.entry.setup.tokenExpiredBody")}</p>
                <Command>docker compose restart assetpilot</Command>
              </div>
            )}
            <div>
              <p className="type-body text-text2">{t("ui.entry.setup.tokenBody")}</p>
              <Command>docker compose logs assetpilot</Command>
            </div>
            <Field
              label={t("ui.entry.setup.tokenLabel")} hint={t("ui.entry.setup.tokenHint")} error={tokenError}
              type="password" required autoComplete="off" spellCheck={false} value={token} onChange={(e) => setToken(e.target.value)}
            />
            <Button type="submit" size="lg">{t("ui.entry.next")}</Button>
          </form>
        </TicketPart>
      )}
      {step === "who" && (
        <TicketPart className="p-6">
          <form className="flex flex-col gap-4" onSubmit={submitWho} noValidate>
            <div>
              <StepTitle key={step}>{t("ui.entry.setup.whoTitle")}</StepTitle>
              <p className="type-body mt-1.5 text-text2">{t("ui.entry.setup.whoBody")}</p>
            </div>
            <Field
              label={t("ui.entry.setup.email")} hint={t("ui.entry.setup.emailHint")} error={whoErrors.email}
              type="email" required autoComplete="username" value={email} onChange={(e) => setEmail(e.target.value)}
            />
            <Field
              label={t("ui.entry.setup.name")} hint={t("ui.entry.setup.nameHint")} error={whoErrors.name}
              type="text" required maxLength={60} autoComplete="nickname" value={displayName} onChange={(e) => setDisplayName(e.target.value)}
            />
            <div className="flex gap-3">{back("token")}<Button type="submit" size="lg" className="flex-1">{t("ui.entry.next")}</Button></div>
          </form>
        </TicketPart>
      )}
      {step === "passkey" && (
        <TicketPart className="p-6">
          <form className="flex flex-col gap-4" onSubmit={submitPasskey}>
            <div>
              <StepTitle key={step}>{t("ui.entry.setup.passkeyTitle")}</StepTitle>
              <p className="type-body mt-1.5 text-text2">{t("ui.entry.setup.passkeyBody")}</p>
            </div>
            <Field
              label={t("ui.entry.recovery.device")} hint={t("ui.entry.recovery.deviceHint")} optional
              type="text" maxLength={60} value={deviceName} onChange={(e) => setDeviceName(e.target.value)} disabled={busy}
            />
            <p className="type-body text-text2">{t("ui.entry.setup.effect")}</p>
            {failure && (failure.kind === "known"
              ? <LoginProblemNote problem={failure.problem} hint={["network", "server"].includes(failure.problem.name) ? t("ui.entry.setup.failedHint") : undefined} />
              : (
                <ProblemNote title={t(`ui.entry.setup.${failure.kind}Title`)} hint={t(`ui.entry.setup.${failure.kind}Hint`)}>
                  {failure.kind === "unsure" && <Link href="/login" className={buttonVariants({ variant: "outline" })}>{t("ui.entry.recovery.tryLogin")}</Link>}
                </ProblemNote>
              ))}
            <div className="flex gap-3">{back("who")}<Button type="submit" size="lg" className="flex-1" loading={busy}>{t("ui.entry.setup.submit")}</Button></div>
            {busy && <p className="type-body text-text2" role="status">{t("ui.entry.setup.submitting")}</p>}
          </form>
        </TicketPart>
      )}
    </EntryTicketPage>
  );
}

function Command({ children }: { children: string }) {
  return <code className="type-body mt-2 block rounded-control bg-surface2 px-3.5 py-2.5 font-mono break-words text-text select-all">{children}</code>;
}
