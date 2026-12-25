"use client";

import { ShieldCheck } from "lucide-react";
import { useCallback, useEffect, useState } from "react";
import { useT } from "@/components/i18n/I18nProvider";
import { Button } from "@/components/ui/button";
import { ReauthNeeded, reloginUrl, confirmWithPasskey, type PasskeyChallenge, type Reauth } from "@/lib/reauthClient";
import { Notice } from "../plan/parts";

/** 伺服器的規則：確認一次之後，五分鐘內可以新增登入方式。 */
export const REAUTH_MS = 5 * 60_000;

/**
 * 新增登入方式前的身分確認。Safari 的每一次 Passkey 提示和彈出視窗都要由使用者按下按鈕觸發，
 * 所以確認完成後不自動接下一步，而是進入 confirmed，讓使用者再按一次。
 */
export function useReauth() {
  const { t } = useT();
  const [step, setStep] = useState<Reauth | "confirmed">("none");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  // 確認過，但是放到超過五分鐘。
  const [expired, setExpired] = useState(false);

  const start = useCallback((kind: Reauth) => {
    setError("");
    setStep((now) => {
      setExpired(now === "confirmed" && kind !== "none");
      return kind;
    });
  }, []);

  async function confirm(issued?: PasskeyChallenge) {
    setError("");
    setBusy(true);
    try {
      await confirmWithPasskey(issued);
      setExpired(false);
      setStep("confirmed");
    } catch {
      setError(t("settings.account.reauth.failed"));
    } finally {
      setBusy(false);
    }
  }

  // 放太久就回到確認那一步，不要等按下去才被拒絕。
  useEffect(() => {
    if (step !== "confirmed") return;
    const timer = window.setTimeout(() => start("passkey"), REAUTH_MS);
    return () => window.clearTimeout(timer);
  }, [step, start]);

  return { step, busy, error, expired, start, confirm };
}

/** 需要確認時顯示說明與按鈕，其他時候顯示 children，也就是原本新增的按鈕。 */
export function ReauthGate({ reauth, children }: { reauth: ReturnType<typeof useReauth>; children: React.ReactNode }) {
  const { t } = useT();
  const ta = (key: string) => t(`settings.account.reauth.${key}`);
  const { step, busy, error, expired, confirm } = reauth;
  if (step === "none") return children;
  if (step === "confirmed") {
    return (
      <div className="grid gap-3 rounded-control bg-surface2 px-4 py-3.5 forced-colors:border">
        <p role="status" className="type-body flex gap-2 text-text"><ShieldCheck aria-hidden="true" strokeWidth={1.75} className="mt-0.5 size-5 shrink-0 text-accent-text" />{ta("confirmed")}</p>
        <div className="flex flex-wrap gap-2">{children}</div>
      </div>
    );
  }
  return (
    <div className="grid gap-3 rounded-control bg-surface2 px-4 py-3.5 forced-colors:border">
      <div role="status" className="type-body text-pretty text-text">
        <p>{ta(step === "passkey" ? "passkeyHint" : "loginHint")}</p>
        {expired && <p className="mt-1 font-semibold">{t("ui.settings.reauth.expired")}</p>}
      </div>
      {error && <Notice role="alert">{error}</Notice>}
      <div className="flex flex-wrap gap-2">
        {step === "passkey" && <Button type="button" onClick={() => confirm()} loading={busy}>{ta("confirm")}</Button>}
        <Relogin variant={step === "passkey" ? "outline" : "default"} disabled={busy} />
      </div>
    </div>
  );
}

/** 重新登入之後回到帳號設定的登入方式。 */
const ACCOUNT_SECURITY = "/settings/account?open=security";

export function Relogin({ returnTo = ACCOUNT_SECURITY, ...props }: { variant: "default" | "outline"; disabled?: boolean; returnTo?: string }) {
  const { t } = useT();
  return (
    <Button type="button" {...props} onClick={() => window.location.assign(reloginUrl(returnTo))}>
      {t("settings.account.reauth.relogin")}
    </Button>
  );
}

/** 需要確認身分的操作失敗的原因。沒有通過確認時，另外提供重新登入的按鈕，登入後回到 returnTo。 */
export function StepUpError({ error, returnTo, flush }: { error: string | ReauthNeeded | null; returnTo?: string; /** 外層已經有間距。 */ flush?: boolean }) {
  const { t } = useT();
  const className = flush ? undefined : "mb-4";
  if (!error) return null;
  if (typeof error === "string") return <Notice role="alert" className={className}>{error}</Notice>;
  return (
    <Notice role="alert" className={className} action={<Relogin variant="outline" returnTo={returnTo} />}>
      {t(`settings.account.reauth.${error.kind === "login" ? "loginHint" : "failed"}`)}
    </Notice>
  );
}
