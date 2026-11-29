"use client";

import { useState, useEffect, useRef } from "react";
import { useRouter } from "next/navigation";
import Image from "next/image";
import Link from "next/link";
import Script from "next/script";
import { useT } from "@/components/i18n/I18nProvider";
import { safeOAuthReturnTo } from "@/lib/loginReturn";
import type { WebLoginConfig } from "@/lib/webLoginConfig";

declare global {
  interface Window {
    google?: {
      accounts?: {
        oauth2?: {
          initCodeClient: (options: Record<string, any>) => {
            requestCode: () => void;
          };
        };
      };
    };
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

export default function LoginClient({ config }: { config: WebLoginConfig }) {
  const router = useRouter();
  const { t, locale } = useT();
  const [error, setError] = useState("");
  const [interactive, setInteractive] = useState(false);
  const [googleScriptSettled, setGoogleScriptSettled] = useState(false);
  const [googleLoading, setGoogleLoading] = useState(false);
  const [passkeyLoading, setPasskeyLoading] = useState(false);
  const [turnstileScriptLoaded, setTurnstileScriptLoaded] = useState(false);
  const [turnstileToken, setTurnstileToken] = useState("");
  const turnstileRef = useRef<HTMLDivElement | null>(null);
  const turnstileWidgetId = useRef<string | null>(null);
  const { googleClientId, googleCodeFlow, turnstileSiteKey } = config;
  const turnstileEnabled = Boolean(turnstileSiteKey);

  function loginDestination() {
    return (
      safeOAuthReturnTo(
        new URLSearchParams(window.location.search).get("returnTo"),
      ) || "/dashboard"
    );
  }

  useEffect(() => {
    const controller = new AbortController();
    setInteractive(true);
    fetch("/api/setup/status", { cache: "no-store", signal: controller.signal })
      .then((r) => r.json())
      .then((s) => {
        if (s?.required && !controller.signal.aborted) router.replace("/setup");
      })
      .catch(() => {});
    return () => controller.abort();
  }, [router]);

  useEffect(() => {
    if (
      !turnstileSiteKey ||
      !turnstileScriptLoaded ||
      !window.turnstile ||
      !turnstileRef.current
    )
      return;
    if (turnstileWidgetId.current) return;
    const widgetId = window.turnstile.render(turnstileRef.current, {
      sitekey: turnstileSiteKey,
      action: "login",
      theme: "auto",
      appearance: "always",
      language: locale,
      callback: (token: string) => {
        setTurnstileToken(token || "");
        if (token) {
          setError((current) =>
            current === t("auth.errors.turnstileRequired") ? "" : current,
          );
        }
      },
      "expired-callback": () => setTurnstileToken(""),
      "error-callback": () => setTurnstileToken(""),
    });
    turnstileWidgetId.current = widgetId;
    return () => {
      window.turnstile?.remove?.(widgetId);
      if (turnstileWidgetId.current === widgetId)
        turnstileWidgetId.current = null;
      setTurnstileToken("");
    };
  }, [turnstileSiteKey, locale, t, turnstileScriptLoaded]);

  function resetTurnstile() {
    if (!turnstileWidgetId.current || !window.turnstile) return;
    window.turnstile.reset(turnstileWidgetId.current);
    setTurnstileToken("");
  }

  function requireTurnstile() {
    if (!turnstileEnabled || turnstileToken) return true;
    setError(t("auth.errors.turnstileRequired"));
    turnstileRef.current?.scrollIntoView({
      block: "center",
      behavior: "smooth",
    });
    return false;
  }

  async function handleGoogleLogin() {
    setError("");
    if (!requireTurnstile()) return;
    if (!googleClientId || !googleCodeFlow) {
      setError(t("auth.errors.googleNotConfigured"));
      return;
    }
    if (!window.google?.accounts?.oauth2?.initCodeClient) {
      setError(t("auth.errors.googleComponentNotLoaded"));
      return;
    }
    setGoogleLoading(true);
    try {
      const redirectUri = window.location.origin;
      const stateRes = await fetch("/api/auth/google/state", {
        cache: "no-store",
      });
      const stateData = await stateRes.json().catch(() => ({}));
      const state = stateData?.state;
      if (!state) throw new Error(t("auth.errors.googleStateFailed"));
      const client = window.google.accounts.oauth2.initCodeClient({
        client_id: googleClientId,
        scope: "openid email profile",
        ux_mode: "popup",
        redirect_uri: redirectUri,
        state,
        callback: async (response: any) => {
          try {
            if (!response?.code) throw new Error(t("auth.errors.googleNoCode"));
            const res = await fetch("/api/auth/google", {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({
                code: response.code,
                redirect_uri: redirectUri,
                state,
                turnstileToken,
              }),
            });
            const data = await res.json().catch(() => ({}));
            if (!res.ok)
              throw new Error(data.error || t("auth.errors.googleFailed"));
            router.push(loginDestination());
            router.refresh();
          } catch (e: any) {
            setError(e.message || t("auth.errors.googleFailed"));
          } finally {
            setGoogleLoading(false);
            if (turnstileEnabled) resetTurnstile();
          }
        },
        error_callback: (err: any) => {
          setError(err?.message || t("auth.errors.googleCancelled"));
          setGoogleLoading(false);
          if (turnstileEnabled) resetTurnstile();
        },
      });
      client.requestCode();
    } catch (e: any) {
      setError(e.message || t("auth.errors.googleFailed"));
      setGoogleLoading(false);
      if (turnstileEnabled) resetTurnstile();
    }
  }

  async function handlePasskeyLogin() {
    setError("");
    if (!requireTurnstile()) return;
    if (!window.PublicKeyCredential) {
      setError(t("auth.errors.passkeyUnsupported"));
      return;
    }
    setPasskeyLoading(true);
    try {
      const [{ client: webauthnClient }, challengeRes] = await Promise.all([
        import("@passwordless-id/webauthn"),
        fetch("/api/auth/passkey/challenge", { cache: "no-store" }),
      ]);
      const {
        key,
        challenge,
        error: challengeError,
      } = await challengeRes.json().catch(() => ({}));
      if (!challengeRes.ok || !key || !challenge)
        throw new Error(
          challengeError || t("auth.errors.passkeyChallengeFailed"),
        );

      const authentication = await webauthnClient.authenticate({
        challenge,
        userVerification: "required",
        timeout: 60000,
      });
      const res = await fetch("/api/auth/passkey/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          authentication,
          challengeKey: key,
          turnstileToken,
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok)
        throw new Error(data.error || t("auth.errors.passkeyFailed"));
      router.push(loginDestination());
      router.refresh();
    } catch (e: any) {
      setError(e.message || t("auth.errors.passkeyFailed"));
    } finally {
      setPasskeyLoading(false);
      if (turnstileEnabled) resetTurnstile();
    }
  }

  const googleEnabled = Boolean(googleClientId && googleCodeFlow);
  const markGoogleScriptSettled = () => setGoogleScriptSettled(true);
  const markTurnstileScriptLoaded = () => setTurnstileScriptLoaded(true);

  return (
    <main className="login-bg">
      {googleEnabled && (
        <Script
          src="https://accounts.google.com/gsi/client"
          strategy="afterInteractive"
          onLoad={markGoogleScriptSettled}
          onReady={markGoogleScriptSettled}
          onError={markGoogleScriptSettled}
        />
      )}
      {turnstileEnabled && (
        <Script
          src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
          strategy="afterInteractive"
          onLoad={markTurnstileScriptLoaded}
          onReady={markTurnstileScriptLoaded}
        />
      )}

      <div className="login-card">
        <div className="login-brand">
          <Link href="/" className="login-home-link" aria-label="AssetPilot">
            <span className="login-logo-ring">
              <Image src="/favicon.svg" alt="" width={32} height={32} />
            </span>
            <h1 className="login-title">AssetPilot</h1>
          </Link>
          <p className="login-subtitle">{t("auth.subtitleLogin")}</p>
        </div>

        <div className="login-form">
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
          <button
            type="button"
            className="login-btn-google"
            onClick={handlePasskeyLogin}
            disabled={!interactive || passkeyLoading}
          >
            {passkeyLoading
              ? t("auth.passkeyVerifying")
              : t("auth.passkeyButton")}
          </button>
          <Link href="/login/recovery" className="login-subtitle">
            {t("auth.recoveryLink")}
          </Link>
          {googleEnabled && (
            <button
              type="button"
              className="login-btn-google"
              onClick={handleGoogleLogin}
              disabled={!interactive || !googleScriptSettled || googleLoading}
            >
              <GoogleIcon />
              {googleLoading
                ? t("auth.googleVerifying")
                : t("auth.googleButton")}
            </button>
          )}
        </div>
      </div>
    </main>
  );
}

function GoogleIcon() {
  return (
    <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true">
      <path
        fill="#4285F4"
        d="M17.64 9.2c0-.637-.057-1.251-.164-1.84H9v3.481h4.844a4.14 4.14 0 0 1-1.796 2.716v2.259h2.908c1.702-1.567 2.684-3.875 2.684-6.615z"
      />
      <path
        fill="#34A853"
        d="M9 18c2.43 0 4.467-.806 5.956-2.184l-2.908-2.259c-.806.54-1.837.86-3.048.86-2.344 0-4.328-1.584-5.036-3.711H.957v2.332A8.997 8.997 0 0 0 9 18z"
      />
      <path
        fill="#FBBC05"
        d="M3.964 10.71A5.41 5.41 0 0 1 3.682 9c0-.593.102-1.17.282-1.71V4.958H.957A8.996 8.996 0 0 0 0 9c0 1.452.348 2.827.957 4.042l3.007-2.332z"
      />
      <path
        fill="#EA4335"
        d="M9 3.58c1.321 0 2.508.454 3.44 1.345l2.582-2.58C13.463.891 11.426 0 9 0A8.997 8.997 0 0 0 .957 4.958L3.964 7.29C4.672 5.163 6.656 3.58 9 3.58z"
      />
    </svg>
  );
}
