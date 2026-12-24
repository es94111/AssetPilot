"use client";

import { useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import Link from "next/link";
import Script from "next/script";
import { ArrowLeft } from "lucide-react";
import { client as webauthnClient } from "@passwordless-id/webauthn";
import {
  KawaiiLockHeartIcon,
  KawaiiShieldCheckIcon,
  KawaiiSparkleIcon,
} from "@/components/icons/KawaiiIcons";
import { useT } from "@/components/i18n/I18nProvider";
import { notifyOfflineQueueLogout } from "@/lib/clientOfflineQueue";

type Step = "verify" | "register" | "done";

declare global {
  interface Window {
    turnstile?: {
      render: (
        container: string | HTMLElement,
        options: Record<string, any>,
      ) => string;
      reset: (widgetId?: string) => void;
      remove?: (widgetId: string) => void;
    };
  }
}

export default function RecoveryPage() {
  const { t, locale } = useT();
  const router = useRouter();
  const [step, setStep] = useState<Step>("verify");
  const [email, setEmail] = useState("");
  const [code, setCode] = useState("");
  const [deviceName, setDeviceName] = useState("");
  const [removeOthers, setRemoveOthers] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [revoked, setRevoked] = useState({ tokens: 0, connections: 0, webhooks: 0, pushes: 0, google: false, admin: false });
  const [config, setConfig] = useState<any>(null);
  const [scriptLoaded, setScriptLoaded] = useState(false);
  const [turnstileToken, setTurnstileToken] = useState("");
  const turnstileRef = useRef<HTMLDivElement | null>(null);
  const widgetId = useRef<string | null>(null);

  const turnstileEnabled =
    !!config?.turnstileEnabled && !!config?.turnstileSiteKey;

  useEffect(() => {
    fetch("/api/config")
      .then((r) => r.json())
      .then(setConfig)
      .catch(() => {});
  }, []);

  useEffect(() => {
    if (
      step !== "verify" ||
      !turnstileEnabled ||
      !scriptLoaded ||
      !window.turnstile ||
      !turnstileRef.current ||
      widgetId.current
    )
      return;
    const id = window.turnstile.render(turnstileRef.current, {
      sitekey: config.turnstileSiteKey,
      action: "login",
      theme: "auto",
      language: locale,
      callback: (token: string) => setTurnstileToken(token || ""),
      "expired-callback": () => setTurnstileToken(""),
      "error-callback": () => setTurnstileToken(""),
    });
    widgetId.current = id;
    return () => {
      window.turnstile?.remove?.(id);
      if (widgetId.current === id) widgetId.current = null;
      setTurnstileToken("");
    };
  }, [step, turnstileEnabled, scriptLoaded, config?.turnstileSiteKey, locale]);

  async function handleVerify(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    if (turnstileEnabled && !turnstileToken) {
      setError(t("auth.errors.turnstileRequired"));
      return;
    }
    setBusy(true);
    try {
      const res = await fetch("/api/auth/recovery/verify", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, code, turnstileToken }),
      });
      if (!res.ok) {
        setError(
          t(
            res.status === 403
              ? "auth.errors.turnstileRequired"
              : res.status === 429 || res.status >= 500
                ? "auth.recovery.tryLater"
                : "auth.recovery.invalid",
          ),
        );
        if (turnstileEnabled && widgetId.current) {
          window.turnstile?.reset(widgetId.current);
          setTurnstileToken("");
        }
        return;
      }
      setCode("");
      setStep("register");
    } catch {
      setError(t("auth.recovery.failed"));
    } finally {
      setBusy(false);
    }
  }

  function leave(path: string) {
    router.replace(path);
    router.refresh();
  }

  async function handleRegister(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    if (!webauthnClient.isAvailable()) {
      setError(t("auth.recovery.unsupported"));
      return;
    }
    setBusy(true);
    let sent = false;
    try {
      const chRes = await fetch("/api/auth/recovery/challenge");
      if (!chRes.ok) throw new Error("challenge");
      const { key, challenge, user } = await chRes.json();
      const registration = await webauthnClient.register({
        challenge,
        user,
        userVerification: "required",
        discoverable: "preferred",
        timeout: 60000,
      });
      sent = true;
      const res = await fetch("/api/auth/recovery/complete", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          registration,
          challengeKey: key,
          deviceName: deviceName.trim(),
          removeOtherPasskeys: removeOthers,
        }),
      });
      if (!res.ok) {
        sent = res.status >= 500;
        throw new Error("complete");
      }
      notifyOfflineQueueLogout();
      // 已經登入成功，讀不到筆數時照常進首頁。
      const result = await res.json().catch(() => ({}));
      const changed = {
        tokens: Number(result.revokedApiTokens) || 0,
        connections: Number(result.revokedAiConnections) || 0,
        webhooks: Number(result.disabledWebhooks) || 0,
        pushes: Number(result.removedPushSubscriptions) || 0,
        google: result.unlinkedGoogle === true,
        admin: result.user?.isSuperAdmin === true,
      };
      if (!Object.values(changed).some(Boolean)) return leave("/dashboard");
      setRevoked(changed);
      setStep("done");
    } catch {
      // 送出之後斷線或伺服器出錯時，復原可能已經生效。
      setError(t(sent ? "auth.recovery.completeFailed" : "auth.recovery.failed"));
    } finally {
      setBusy(false);
    }
  }

  // 有多種要重新設定時到帳號設定，那裡有各項的入口。
  const settings = [
    ...(revoked.tokens || revoked.webhooks ? ["/settings/api-integration"] : []),
    ...(revoked.connections ? ["/settings/mcp"] : []),
    ...(revoked.pushes ? ["/settings/notifications"] : []),
    ...(revoked.google ? ["/settings/account"] : []),
    ...(revoked.admin ? ["/settings/admin"] : []),
  ];

  return (
    <main className="login-bg overflow-hidden">
      {turnstileEnabled && (
        <Script
          src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
          strategy="afterInteractive"
          onLoad={() => setScriptLoaded(true)}
        />
      )}

      {/* Soft pastel clouds & sparkles */}
      <div className="pointer-events-none absolute inset-0 overflow-hidden" aria-hidden="true">
        <div className="absolute -left-20 top-12 h-64 w-64 rounded-full bg-[var(--primary-light-bg)] opacity-85 blur-3xl" />
        <div className="absolute -right-16 bottom-12 h-72 w-72 rounded-full bg-[var(--net-bg)] opacity-75 blur-3xl" />
      </div>

      <div className="login-card rounded-3xl">
        <div className="login-brand !mb-5">
          <span
            aria-hidden="true"
            className="login-logo-ring relative !h-16 !w-16 !rounded-2xl border border-[var(--border)]"
          >
            {step === "verify" ? (
              <KawaiiLockHeartIcon size={34} aria-hidden="true" />
            ) : (
              <KawaiiShieldCheckIcon size={34} aria-hidden="true" />
            )}
            <span className="absolute -end-1.5 -top-1.5 flex h-5 w-5 items-center justify-center rounded-full border border-[var(--border)] bg-[var(--surface)] shadow-xs">
              <KawaiiSparkleIcon size={12} aria-hidden="true" />
            </span>
          </span>
          <h1 className="login-title">{t("auth.recovery.title")}</h1>
        </div>

        {step === "verify" ? (
          <form className="login-form" onSubmit={handleVerify}>
            <p className="login-subtitle text-center">{t("auth.recovery.subtitle")}</p>
            <input
              type="email"
              required
              autoComplete="username"
              aria-label={t("auth.recovery.email")}
              placeholder={t("auth.recovery.email")}
              className="login-input rounded-2xl"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
            />
            <input
              type="text"
              required
              autoComplete="off"
              spellCheck={false}
              aria-label={t("auth.recovery.code")}
              placeholder={t("auth.recovery.code")}
              className="login-input rounded-2xl"
              value={code}
              onChange={(e) => setCode(e.target.value)}
            />
            {turnstileEnabled && (
              <div
                className="login-turnstile"
                ref={turnstileRef}
                aria-label={t("auth.turnstileAria")}
              />
            )}
            {error && (
              <p className="login-error" role="alert">
                {error}
              </p>
            )}
            <button type="submit" className="login-btn-primary flex items-center justify-center gap-2 rounded-2xl" disabled={busy}>
              <KawaiiLockHeartIcon size={18} aria-hidden="true" />
              <span>{busy ? t("auth.recovery.verifying") : t("auth.recovery.verify")}</span>
            </button>
          </form>
        ) : step === "done" ? (
          <div className="login-form">
            <h2 className="login-subtitle text-center font-semibold">{t("auth.recovery.doneTitle")}</h2>
            <div className="login-subtitle flex flex-col gap-2 text-center" role="status">
              {revoked.tokens + revoked.connections > 0 && (
                <p>
                  {t(
                    revoked.connections === 0
                      ? "auth.recovery.revokedTokens"
                      : revoked.tokens === 0
                        ? "auth.recovery.revokedConnections"
                        : "auth.recovery.revokedBoth",
                    { tokens: revoked.tokens, connections: revoked.connections },
                  )}
                </p>
              )}
              {revoked.google && (
                <p>
                  {t("auth.recovery.unlinkedGoogle")}
                  {t("auth.recovery.googleOtherEmail")}
                </p>
              )}
              {revoked.webhooks > 0 && <p>{t("auth.recovery.disabledWebhooks", { webhooks: revoked.webhooks })}</p>}
              {revoked.pushes > 0 && <p>{t("auth.recovery.removedPushes", { pushes: revoked.pushes })}</p>}
              {/* 先前拿到帳號的人可能改過這些全站設定，復原不會自動還原。 */}
              {revoked.admin && <p>{t("auth.recovery.adminCheck")}</p>}
            </div>
            <button type="button" className="login-btn-primary rounded-2xl" onClick={() => leave("/dashboard")}>
              {t("auth.recovery.goHome")}
            </button>
            {settings.length > 0 && (
              <button
                type="button"
                className="login-btn-google rounded-2xl"
                onClick={() => leave(settings.length === 1 ? settings[0] : "/settings/account")}
              >
                {t(revoked.tokens + revoked.connections > 0 ? "auth.recovery.recreate" : "auth.recovery.openSettings")}
              </button>
            )}
          </div>
        ) : (
          <form className="login-form" onSubmit={handleRegister}>
            <h2 className="login-subtitle text-center font-semibold">{t("auth.recovery.registerTitle")}</h2>
            <p className="login-subtitle text-center">{t("auth.recovery.registerHint")}</p>
            <input
              type="text"
              aria-label={t("auth.recovery.deviceName")}
              placeholder={t("auth.recovery.deviceName")}
              className="login-input rounded-2xl"
              value={deviceName}
              maxLength={60}
              onChange={(e) => setDeviceName(e.target.value)}
            />
            <label className="flex items-start gap-2 rounded-2xl border border-[var(--border)] bg-[var(--surface-subtle)]/70 p-3 text-sm text-[var(--text-secondary)]">
              <input
                type="checkbox"
                checked={removeOthers}
                onChange={(e) => setRemoveOthers(e.target.checked)}
                className="mt-0.5"
              />
              <span>{t("auth.recovery.removeOthers")}</span>
            </label>
            {error && (
              <p className="login-error" role="alert">
                {error}
              </p>
            )}
            <button type="submit" className="login-btn-primary flex items-center justify-center gap-2 rounded-2xl" disabled={busy}>
              <KawaiiShieldCheckIcon size={18} aria-hidden="true" />
              <span>{busy ? t("auth.recovery.registering") : t("auth.recovery.register")}</span>
            </button>
          </form>
        )}

        {step !== "done" && (
          <div className="mt-4 text-center">
            <Link
              href="/login"
              className="login-subtitle inline-flex items-center justify-center gap-1.5 rounded-xl px-2 py-1 font-medium transition-colors hover:text-[var(--primary)]"
            >
              <ArrowLeft size={15} aria-hidden="true" className="rtl:rotate-180" />
              <span>{t("auth.recovery.back")}</span>
            </Link>
          </div>
        )}
      </div>
    </main>
  );
}
