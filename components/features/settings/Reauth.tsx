"use client";

import { useState } from "react";
import { useT } from "@/components/i18n/I18nProvider";
import { Button } from "@/components/ui/button";
import { RELOGIN_URL, ReauthNeeded, confirmWithPasskey, type PasskeyChallenge, type Reauth } from "@/lib/reauthClient";

/**
 * 新增登入方式前的身分確認。Safari 的每一次 Passkey 提示和彈出視窗都要由使用者按下按鈕觸發，
 * 所以確認完成後不自動接下一步，而是進入 confirmed，讓使用者再按一次。
 */
export function useReauth() {
  const { t } = useT();
  const [step, setStep] = useState<Reauth | "confirmed">("none");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  function start(kind: Reauth) {
    setError("");
    setStep(kind);
  }

  async function confirm(issued?: PasskeyChallenge) {
    setError("");
    setBusy(true);
    try {
      await confirmWithPasskey(issued);
      setStep("confirmed");
    } catch {
      setError(t("settings.account.reauth.failed"));
    } finally {
      setBusy(false);
    }
  }

  return { step, busy, error, start, confirm };
}

/** 需要確認時顯示說明與按鈕，其他時候顯示 children，也就是原本新增的按鈕。 */
export function ReauthGate({ reauth, children }: { reauth: ReturnType<typeof useReauth>; children: React.ReactNode }) {
  const { t } = useT();
  const ta = (key: string) => t(`settings.account.reauth.${key}`);
  const { step, busy, error, confirm } = reauth;
  if (step === "none") return children;
  if (step === "confirmed") {
    return (
      <>
        <p role="status" className="mb-3 text-sm text-[var(--text-secondary)]">{ta("confirmed")}</p>
        {children}
      </>
    );
  }
  return (
    <div>
      <p role="status" className="mb-3 text-sm text-[var(--text-secondary)]">
        {ta(step === "passkey" ? "passkeyHint" : "loginHint")}
      </p>
      {error && <p role="alert" className="mb-3 text-sm text-[var(--danger)]">{error}</p>}
      <div className="flex flex-wrap gap-3">
        {step === "passkey" && (
          <Button onClick={() => confirm()} disabled={busy}>{ta("confirm")}</Button>
        )}
        <Relogin variant={step === "passkey" ? "outline" : "default"} disabled={busy} />
      </div>
    </div>
  );
}

function Relogin(props: { variant: "default" | "outline"; disabled?: boolean }) {
  const { t } = useT();
  return <Button {...props} onClick={() => window.location.assign(RELOGIN_URL)}>{t("settings.account.reauth.relogin")}</Button>;
}

/** 更換復原碼或刪除帳號失敗的原因。沒有通過身分驗證時，另外提供重新登入的按鈕。 */
export function StepUpError({ error }: { error: string | ReauthNeeded }) {
  const { t } = useT();
  if (!error) return null;
  if (typeof error === "string") return <p role="alert" className="mb-4 text-sm text-[var(--danger)]">{error}</p>;
  return (
    <div className="mb-4">
      <p role="alert" className="mb-3 text-sm text-[var(--text-secondary)]">
        {t(`settings.account.reauth.${error.kind === "login" ? "loginHint" : "failed"}`)}
      </p>
      <Relogin variant="outline" />
    </div>
  );
}
