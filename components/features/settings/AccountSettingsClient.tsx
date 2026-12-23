"use client";

import { useState, useEffect, useCallback } from "react";
import Link from "next/link";
import { AlertTriangle, ChevronRight, LogOut, Smartphone, User } from "lucide-react";
import Disclosure from "@/components/ui/Disclosure";
import {
  KawaiiCoinBadge,
  KawaiiExportTrayIcon,
  KawaiiInfoBoardIcon,
  KawaiiLockHeartIcon,
  KawaiiMoonCloudIcon,
  KawaiiSettingsFlowerIcon,
  KawaiiShieldCheckIcon,
  KawaiiSparkleIcon,
  KawaiiSunCloudIcon,
} from "@/components/icons/KawaiiIcons";
import { notifyOfflineQueueLogout } from "@/lib/clientOfflineQueue";
import { client as webauthnClient } from "@passwordless-id/webauthn";
import { apiGet, apiPut, apiPost, apiDelete } from "@/lib/clientApi";
import { LoadErrorState, PageSkeleton } from "@/components/ui/AsyncState";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/Input";
import Modal from "@/components/ui/Modal";
import { useT } from "@/components/i18n/I18nProvider";
import { localeTag } from "@/lib/i18n/localeTag";

function isMessageError(message: string) {
  return /\u5931\u6557|\u932f\u8aa4|\u683c\u5f0f|\u4e0d\u53ef|\u8acb|failed|invalid|required|cannot|please/i.test(
    message,
  );
}

export default function AccountSettingsClient() {
  const { locale, t } = useT();
  const dateLocale = localeTag(locale);
  const ta = (key: string, vars?: Record<string, string | number>) =>
    t(`settings.account.${key}`, vars);
  const [profile, setProfile] = useState<any>(null);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<unknown>(null);

  // Display name
  const [displayName, setDisplayName] = useState("");
  const [dnSaving, setDnSaving] = useState(false);
  const [dnMsg, setDnMsg] = useState("");

  // Theme
  const [themeMode, setThemeMode] = useState("system");
  const [themeSaving, setThemeSaving] = useState(false);
  const [defaultCurrency, setDefaultCurrency] = useState("TWD");
  const [currencySaving, setCurrencySaving] = useState(false);
  const [currencyMsg, setCurrencyMsg] = useState("");

  // Passkeys
  const [passkeys, setPasskeys] = useState<any[]>([]);
  const [pkLoading, setPkLoading] = useState(false);
  const [pkError, setPkError] = useState("");
  const [rcStatus, setRcStatus] = useState<{
    generated: boolean;
    remaining: number;
  } | null>(null);
  const [rcCodes, setRcCodes] = useState<string[]>([]);
  const [rcBusy, setRcBusy] = useState(false);
  const [rcError, setRcError] = useState("");

  const [loginAudit, setLoginAudit] = useState<any[]>([]);
  const [auditLoading, setAuditLoading] = useState(false);
  const [sessions, setSessions] = useState<any[]>([]);
  const [sessionsLoading, setSessionsLoading] = useState(false);
  const [sessionsMsg, setSessionsMsg] = useState("");
  const [googleMsg, setGoogleMsg] = useState("");
  const [deleteMsg, setDeleteMsg] = useState("");
  const [deleteOpen, setDeleteOpen] = useState(false);
  const [deleteConfirmEmail, setDeleteConfirmEmail] = useState("");
  const [deleting, setDeleting] = useState(false);
  const [signingOut, setSigningOut] = useState(false);
  const [signOutError, setSignOutError] = useState(false);
  // 智慧輔助（分類建議／固定收支偵測）總開關（issue #252）。
  const [smartAssistEnabled, setSmartAssistEnabled] = useState(true);
  const [smartAssistSaving, setSmartAssistSaving] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    setLoadError(null);
    try {
      const res = await apiGet("/api/auth/me");
      const u = res.user || res;
      setProfile(u);
      setDisplayName(u.displayName || u.display_name || "");
      setThemeMode(u.themeMode || u.theme_mode || "system");
      setDefaultCurrency(
        String(u.defaultCurrency || u.default_currency || "TWD").toUpperCase(),
      );
    } catch (error) {
      setLoadError(error);
    }
    setLoading(false);
  }, []);

  const loadSmartAssist = useCallback(async () => {
    try {
      const res = await apiGet("/api/user/settings/smart-assist");
      setSmartAssistEnabled(res?.enabled !== false);
    } catch (_) {}
  }, []);

  async function handleSmartAssist(next: boolean) {
    setSmartAssistEnabled(next);
    setSmartAssistSaving(true);
    try {
      await apiPut("/api/user/settings/smart-assist", { enabled: next });
    } catch (_) {
      setSmartAssistEnabled(!next);
    }
    setSmartAssistSaving(false);
  }

  const loadPasskeys = useCallback(async () => {
    setPkLoading(true);
    try {
      const res = await apiGet("/api/account/passkeys");
      setPasskeys(res.passkeys || []);
    } catch (_) {}
    setPkLoading(false);
  }, []);

  const loadLoginAudit = useCallback(async () => {
    setAuditLoading(true);
    try {
      const res = await apiGet("/api/user/login-audit");
      setLoginAudit(res.logs || []);
    } catch (_) {}
    setAuditLoading(false);
  }, []);

  const loadSessions = useCallback(async () => {
    setSessionsLoading(true);
    try {
      const res = await apiGet("/api/account/sessions");
      setSessions(res.sessions || []);
    } catch (_) {}
    setSessionsLoading(false);
  }, []);

  useEffect(() => {
    load();
    loadPasskeys();
    loadSessions();
    loadLoginAudit();
    loadSmartAssist();
  }, [load, loadPasskeys, loadSessions, loadLoginAudit, loadSmartAssist]);

  async function handleDisplayName(e: React.FormEvent) {
    e.preventDefault();
    if (!displayName.trim()) {
      setDnMsg(ta("messages.displayNameRequired"));
      return;
    }
    setDnSaving(true);
    setDnMsg("");
    try {
      await apiPut("/api/account/display-name", {
        displayName: displayName.trim(),
      });
      setDnMsg(ta("messages.displayNameUpdated"));
      await load();
    } catch (e: any) {
      setDnMsg(e.message || ta("messages.updateFailed"));
    }
    setDnSaving(false);
  }

  async function handleTheme(mode: string) {
    setThemeMode(mode);
    setThemeSaving(true);
    try {
      await apiPut("/api/account/theme", { themeMode: mode });
    } catch (_) {}
    setThemeSaving(false);
  }

  async function handleDeletePasskey(credId: string) {
    if (!confirm(ta("messages.deletePasskeyConfirm"))) return;
    try {
      await apiDelete(`/api/account/passkey/${encodeURIComponent(credId)}`);
      await loadPasskeys();
    } catch (e: any) {
      alert(e.message);
    }
  }

  async function handleDefaultCurrency(e: React.FormEvent) {
    e.preventDefault();
    const currency = defaultCurrency.trim().toUpperCase();
    if (!/^[A-Z]{3}$/.test(currency)) {
      setCurrencyMsg(ta("messages.currencyInvalid"));
      return;
    }
    setCurrencySaving(true);
    setCurrencyMsg("");
    try {
      const res = await apiPut("/api/user/settings/default-currency", {
        defaultCurrency: currency,
      });
      setDefaultCurrency(res.defaultCurrency || currency);
      setCurrencyMsg(ta("messages.currencyUpdated"));
      await load();
    } catch (e: any) {
      setCurrencyMsg(e.message || ta("messages.currencyUpdateFailed"));
    }
    setCurrencySaving(false);
  }

  async function handleLogoutSession(sessionId: string, isCurrent: boolean) {
    setSessionsMsg("");
    try {
      await apiDelete(`/api/account/sessions/${encodeURIComponent(sessionId)}`);
      if (isCurrent) {
        window.location.href = "/login";
        return;
      }
      setSessionsMsg(ta("messages.sessionLoggedOut"));
      await loadSessions();
    } catch (e: any) {
      setSessionsMsg(e.message || ta("messages.sessionLogoutFailed"));
    }
  }

  const loadRecoveryStatus = useCallback(async () => {
    try {
      const s = (await apiGet("/api/account/recovery-codes")) as {
        generated: boolean;
        remaining: number;
      };
      setRcStatus(s);
    } catch {
      setRcStatus(null);
    }
  }, []);

  useEffect(() => {
    loadRecoveryStatus();
  }, [loadRecoveryStatus]);

  async function handleGenerateRecoveryCodes() {
    setRcError("");
    if (rcStatus?.generated && !window.confirm(ta("recovery.confirmRegenerate")))
      return;
    setRcBusy(true);
    try {
      let res: { codes: string[] };
      const first = await fetch("/api/account/recovery-codes", {
        method: "POST",
        credentials: "include",
        headers: { "Content-Type": "application/json" },
        body: "{}",
      });
      const firstData = await first.json().catch(() => ({}));
      if (first.ok) {
        res = firstData as { codes: string[] };
      } else if (first.status === 403 && firstData.reauthRequired) {
        // 登入已逾近期窗口時，改以 Passkey（UV）重新驗證後再試。
        if (!webauthnClient.isAvailable()) throw new Error(ta("recovery.reauthFailed"));
        const { key, challenge } = (await apiGet(
          "/api/account/passkey/challenge",
        )) as { key: string; challenge: string };
        const authentication = await webauthnClient.authenticate({
          challenge,
          userVerification: "required",
          timeout: 60000,
        });
        res = (await apiPost("/api/account/recovery-codes", {
          authentication,
          challengeKey: key,
        })) as { codes: string[] };
      } else {
        throw new Error(firstData.error || ta("recovery.failed"));
      }
      setRcCodes(res.codes);
      await loadRecoveryStatus();
    } catch (e: any) {
      setRcError(e.message || ta("recovery.failed"));
    } finally {
      setRcBusy(false);
    }
  }

  function downloadRecoveryCodes() {
    const blob = new Blob([rcCodes.join("\n") + "\n"], { type: "text/plain" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = "assetpilot-recovery-codes.txt";
    a.click();
    URL.revokeObjectURL(url);
  }

  async function copyRecoveryCodes() {
    try {
      await navigator.clipboard.writeText(rcCodes.join("\n"));
      setRcError(ta("recovery.copied"));
    } catch {
      setRcError(ta("recovery.failed"));
    }
  }

  async function handleRegisterPasskey() {
    setPkError("");
    if (!webauthnClient.isAvailable()) {
      setPkError(ta("messages.passkeyUnsupported"));
      return;
    }
    try {
      const { key, challenge } = (await apiGet(
        "/api/account/passkey/challenge",
      )) as { key: string; challenge: string };
      const deviceName =
        navigator.userAgent.includes("iPhone") ||
        navigator.userAgent.includes("iPad")
          ? "iPhone/iPad"
          : navigator.userAgent.includes("Android")
            ? ta("messages.androidDevice")
            : ta("messages.computerDevice");

      const registration = await webauthnClient.register({
        challenge,
        user: {
          id: profile?.id || key,
          name: profile?.email || "user",
          displayName:
            profile?.displayName ||
            profile?.display_name ||
            profile?.email ||
            "user",
        },
        userVerification: "required",
        discoverable: "preferred",
        timeout: 60000,
      });

      await apiPost("/api/account/passkey/register", {
        registration,
        deviceName,
        challengeKey: key,
      });
      await loadPasskeys();
    } catch (e: any) {
      setPkError(e.message || ta("messages.passkeyRegisterFailed"));
    }
  }

  async function handleLinkGoogle() {
    setGoogleMsg("");
    const credential = window.prompt(ta("messages.googleTokenPrompt"));
    if (!credential) return;
    try {
      await apiPost("/api/account/link-google", { credential });
      setGoogleMsg(ta("messages.googleLinked"));
      await load();
    } catch (e: any) {
      setGoogleMsg(e.message || ta("messages.googleLinkFailed"));
    }
  }

  async function handleUnlinkGoogle() {
    setGoogleMsg("");
    try {
      await apiDelete("/api/account/settings/google");
      setGoogleMsg(ta("messages.googleUnlinked"));
      await load();
    } catch (e: any) {
      setGoogleMsg(e.message || ta("messages.googleUnlinkFailed"));
    }
  }

  function openDeleteModal() {
    setDeleteMsg("");
    setDeleteConfirmEmail("");
    setDeleteOpen(true);
  }

  async function confirmDeleteAccount() {
    setDeleteMsg("");
    if (
      deleteConfirmEmail.trim().toLowerCase() !==
      String(profile?.email || "")
        .trim()
        .toLowerCase()
    ) {
      setDeleteMsg(ta("messages.deleteEmailMismatch"));
      return;
    }
    setDeleting(true);
    try {
      let res = await fetch("/api/account/settings/delete", {
        method: "DELETE",
        credentials: "include",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ confirmEmail: deleteConfirmEmail.trim() }),
      });
      let data = await res.json().catch(() => ({}));
      if (res.status === 403 && data.reauthRequired) {
        // 登入已逾近期窗口時，改以 Passkey（UV）重新驗證後再試（後端強制）。
        if (!webauthnClient.isAvailable())
          throw new Error(ta("recovery.reauthFailed"));
        const { key, challenge } = (await apiGet(
          "/api/account/passkey/challenge",
        )) as { key: string; challenge: string };
        const authentication = await webauthnClient.authenticate({
          challenge,
          userVerification: "required",
          timeout: 60000,
        });
        res = await fetch("/api/account/settings/delete", {
          method: "DELETE",
          credentials: "include",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            confirmEmail: deleteConfirmEmail.trim(),
            authentication,
            challengeKey: key,
          }),
        });
        data = await res.json().catch(() => ({}));
      }
      if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
      setDeleteOpen(false);
      window.location.href = "/";
    } catch (e: any) {
      setDeleteMsg(e.message || ta("messages.deleteFailed"));
    }
    setDeleting(false);
  }

  async function signOut() {
    setSigningOut(true);
    setSignOutError(false);
    try {
      const response = await fetch('/api/auth/logout', { method: 'POST' });
      if (!response.ok) throw new Error();
      notifyOfflineQueueLogout();
      window.location.assign('/login');
    } catch {
      setSignOutError(true);
      setSigningOut(false);
    }
  }

  if (loading)
    return <PageSkeleton />;
  if (loadError) return <LoadErrorState error={loadError} onRetry={load} />;

  return (
    <div className="mx-auto w-full max-w-4xl space-y-4">
      <div className="flex items-center gap-3">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-[var(--primary-light-bg)] text-[var(--primary)] shadow-sm">
          <KawaiiSettingsFlowerIcon size={24} aria-hidden="true" />
        </span>
        <div>
          <h2 className="text-2xl font-bold tracking-tight text-[var(--text)]">{ta("title")}</h2>
          <p className="break-all text-sm text-[var(--text-secondary)]">{profile?.email}</p>
        </div>
      </div>

      <Disclosure name="account-settings" title={t('ux.preferences')}>
        <div className="divide-y divide-[var(--border)]">
      {/* Language */}
      <div className="py-4">
      </div>

      {/* Display Name */}
      <div className="py-4">
        <h3 className="flex items-center gap-2 text-lg font-semibold mb-4">
          <User size={18} className="text-[var(--primary)]" aria-hidden="true" />
          {ta("editDisplayName")}
        </h3>
        <form onSubmit={handleDisplayName}>
          <Input
            label={ta("displayName")}
            value={displayName}
            onChange={(e: React.ChangeEvent<HTMLInputElement>) =>
              setDisplayName(e.target.value)
            }
            maxLength={50}
          />
          {dnMsg && (
            <p
              className={`text-sm mt-2 ${isMessageError(dnMsg) ? "text-red-500" : "text-green-600"}`}
            >
              {dnMsg}
            </p>
          )}
          <Button type="submit" className="mt-4" disabled={dnSaving}>
            {dnSaving ? ta("saving") : ta("updateName")}
          </Button>
        </form>
      </div>

      {/* Theme Mode */}
      <div className="py-4">
        <h3 className="flex items-center gap-2 text-lg font-semibold mb-4">
          <KawaiiSunCloudIcon size={19} aria-hidden="true" />
          {ta("themeTitle")}
        </h3>
        <div className="flex flex-wrap gap-4">
          {[
            ["system", ta("theme.system")],
            ["light", ta("theme.light")],
            ["dark", ta("theme.dark")],
          ].map(([val, label]) => (
            <label key={val} className="inline-flex items-center gap-2 rounded-full border border-[var(--border)] bg-[var(--surface)] px-3.5 py-1.5 text-sm cursor-pointer hover:bg-[var(--surface-hover)]">
              <input
                type="radio"
                name="themeMode"
                value={val}
                checked={themeMode === val}
                onChange={() => handleTheme(val)}
                className="w-4 h-4"
              />
              {val === "dark" ? <KawaiiMoonCloudIcon size={15} aria-hidden="true" /> : val === "light" ? <KawaiiSunCloudIcon size={15} aria-hidden="true" /> : <KawaiiSparkleIcon size={15} aria-hidden="true" />}
              {label}
            </label>
          ))}
        </div>
      </div>

      {/* Smart assist (issue #252) */}
      <div className="py-4">
        <h3 className="flex items-center gap-2 text-lg font-semibold mb-2">
          <KawaiiSparkleIcon size={18} className="text-[var(--primary)]" aria-hidden="true" />
          {ta("smartAssistTitle")}
        </h3>
        <p className="text-sm text-[var(--text-secondary)] mb-3">{ta("smartAssistDescription")}</p>
        <label className="flex items-center gap-2 cursor-pointer text-sm">
          <input
            type="checkbox"
            className="w-4 h-4"
            checked={smartAssistEnabled}
            disabled={smartAssistSaving}
            onChange={(e) => handleSmartAssist(e.target.checked)}
          />
          {ta("smartAssistEnable")}
        </label>
      </div>

      <div className="py-4">
        <h3 className="flex items-center gap-2 text-lg font-semibold mb-4">
          <KawaiiCoinBadge size={19} aria-hidden="true" />
          {ta("defaultCurrency")}
        </h3>
        <form onSubmit={handleDefaultCurrency} className="space-y-3 max-w-xs">
          <Input
            label={ta("currencyCode")}
            value={defaultCurrency}
            onChange={(e: React.ChangeEvent<HTMLInputElement>) =>
              setDefaultCurrency(e.target.value.toUpperCase())
            }
            maxLength={3}
            placeholder="TWD"
          />
          {currencyMsg && (
            <p
              className={`text-sm ${isMessageError(currencyMsg) ? "text-red-500" : "text-green-600"}`}
            >
              {currencyMsg}
            </p>
          )}
          <Button type="submit" disabled={currencySaving}>
            {currencySaving ? ta("saving") : ta("updateDefaultCurrency")}
          </Button>
        </form>
      </div>

        </div>
      </Disclosure>

      <Disclosure name="account-settings" title={t('ux.security')}>
        <div className="divide-y divide-[var(--border)]">
      {/* Passkeys */}
      <div className="py-4">
        <h3 className="flex items-center gap-2 text-lg font-semibold mb-4">
          <KawaiiLockHeartIcon size={18} aria-hidden="true" />
          {ta("passkeyTitle")}
        </h3>
        {pkError && <div className="text-red-500 text-sm mb-4">{pkError}</div>}
        {pkLoading && <p className="text-slate-500">{t("common.loading")}</p>}
        {!pkLoading && passkeys.length === 0 && (
          <p className="text-[var(--text-secondary)] text-sm">{ta("noPasskeys")}</p>
        )}
        <div className="space-y-2">
          {passkeys.map((pk: any) => (
            <div
              key={pk.id}
              className="flex items-center justify-between p-3 border border-[var(--border)] bg-[var(--surface)] rounded-xl"
            >
              <span className="font-medium text-sm">
                {pk.deviceName || "Passkey"}
              </span>
              <Button
                variant="ghost"
                size="icon"
                onClick={() => handleDeletePasskey(pk.credId || pk.id)}
                className="text-red-500 hover:text-red-700"
              >
                ✕
              </Button>
            </div>
          ))}
        </div>
        <Button className="mt-4" onClick={handleRegisterPasskey}>
          {ta("addPasskey")}
        </Button>
      </div>

      {/* Recovery codes */}
      <div className="py-4">
        <h3 className="flex items-center gap-2 text-lg font-semibold mb-2">
          <KawaiiShieldCheckIcon size={18} aria-hidden="true" />
          {ta("recovery.title")}
        </h3>
        <p className="text-sm text-slate-500 mb-4">{ta("recovery.desc")}</p>
        {rcError && <div className="text-red-500 text-sm mb-4">{rcError}</div>}
        <p className="text-sm mb-4">
          {rcStatus?.generated
            ? ta("recovery.remaining", { count: rcStatus.remaining })
            : ta("recovery.notGenerated")}
        </p>
        {rcCodes.length > 0 && (
          <div className="mb-4">
            <p className="text-sm text-amber-600 mb-2">
              {ta("recovery.shownOnce")}
            </p>
            <ul className="grid grid-cols-1 sm:grid-cols-2 gap-2 font-mono text-sm p-3 border rounded-md">
              {rcCodes.map((c) => (
                <li key={c}>{c}</li>
              ))}
            </ul>
            <div className="flex gap-2 mt-3">
              <Button variant="outline" onClick={copyRecoveryCodes}>
                {ta("recovery.copy")}
              </Button>
              <Button variant="outline" onClick={downloadRecoveryCodes}>
                {ta("recovery.download")}
              </Button>
              <Button
                onClick={() => {
                  setRcCodes([]);
                  setRcError("");
                }}
              >
                {ta("recovery.done")}
              </Button>
            </div>
          </div>
        )}
        <Button onClick={handleGenerateRecoveryCodes} disabled={rcBusy}>
          {rcStatus?.generated
            ? ta("recovery.regenerate")
            : ta("recovery.generate")}
        </Button>
      </div>

      <div className="py-4">
        <h3 className="text-lg font-semibold mb-4">{ta("googleTitle")}</h3>
        <p className="text-sm text-slate-500 mb-4">
          {ta("statusPrefix")}
          {profile?.googleLinked ? ta("linkedGoogle") : ta("notLinkedGoogle")}
        </p>
        <div className="flex gap-3 flex-wrap">
          {!profile?.googleLinked && (
            <Button onClick={handleLinkGoogle}>{ta("linkGoogle")}</Button>
          )}
          {profile?.googleLinked && (
            <Button variant="outline" onClick={handleUnlinkGoogle}>
              {ta("unlink")}
            </Button>
          )}
        </div>
        {googleMsg && (
          <p className="text-sm text-slate-600 mt-3">{googleMsg}</p>
        )}
      </div>

      <div className="py-4">
        <div className="flex items-center justify-between mb-4">
          <h3 className="flex items-center gap-2 text-lg font-semibold">
            <Smartphone size={18} className="text-[var(--primary)]" aria-hidden="true" />
            {ta("sessionsTitle")}
          </h3>
          <Button variant="outline" onClick={loadSessions}>
            {ta("refresh")}
          </Button>
        </div>
        {sessionsMsg && (
          <p
            className={`text-sm mb-3 ${isMessageError(sessionsMsg) ? "text-red-500" : "text-green-600"}`}
          >
            {sessionsMsg}
          </p>
        )}
        {sessionsLoading ? (
          <p className="text-slate-500">{t("common.loading")}</p>
        ) : (
          <div className="overflow-x-auto">
            <table className="min-w-full text-sm">
              <thead>
                <tr className="border-b text-slate-500">
                  <th className="text-left py-2 pr-4">{ta("deviceName")}</th>
                  <th className="text-left py-2 pr-4">{ta("loginTime")}</th>
                  <th className="text-left py-2 pr-4">{ta("loginIp")}</th>
                  <th className="text-left py-2">{ta("actions")}</th>
                </tr>
              </thead>
              <tbody>
                {sessions.map((session: any) => (
                  <tr key={session.id} className="border-b last:border-0">
                    <td className="py-3 pr-4 font-medium">
                      {session.deviceName || ta("unknownDevice")}
                      {session.isCurrent ? ta("currentDeviceSuffix") : ""}
                    </td>
                    <td className="py-3 pr-4">
                      {new Date(Number(session.loginAt) || 0).toLocaleString(
                        dateLocale,
                      )}
                    </td>
                    <td className="py-3 pr-4">
                      {session.ipAddress || "unknown"}
                    </td>
                    <td className="py-3">
                      <Button
                        variant="outline"
                        onClick={() =>
                          handleLogoutSession(session.id, !!session.isCurrent)
                        }
                      >
                        {ta("signOut")}
                      </Button>
                    </td>
                  </tr>
                ))}
                {sessions.length === 0 && (
                  <tr>
                    <td colSpan={4} className="py-3 text-slate-500">
                      {ta("noSessions")}
                    </td>
                  </tr>
                )}
              </tbody>
            </table>
          </div>
        )}
      </div>

      <div className="py-4">
        <div className="flex items-center justify-between mb-4">
          <h3 className="flex items-center gap-2 text-lg font-semibold">
            <KawaiiInfoBoardIcon size={18} aria-hidden="true" />
            {ta("auditTitle")}
          </h3>
          <Button variant="outline" onClick={loadLoginAudit}>
            {ta("refresh")}
          </Button>
        </div>
        {auditLoading ? (
          <p className="text-slate-500">{t("common.loading")}</p>
        ) : (
          <div className="overflow-x-auto">
            <table className="min-w-full text-sm">
              <thead>
                <tr className="border-b text-slate-500">
                  <th className="text-left py-2 pr-4">{ta("loginTime")}</th>
                  <th className="text-left py-2 pr-4">IP</th>
                  <th className="text-left py-2 pr-4">{ta("country")}</th>
                  <th className="text-left py-2 pr-4">{ta("method")}</th>
                  <th className="text-left py-2 pr-4">{ta("device")}</th>
                  <th className="text-left py-2">{ta("adminLogin")}</th>
                </tr>
              </thead>
              <tbody>
                {loginAudit.map((log, index) => (
                  <tr
                    key={`${log.loginAt}-${index}`}
                    className="border-b last:border-0"
                  >
                    <td className="py-3 pr-4">
                      {new Date(Number(log.loginAt) || 0).toLocaleString(
                        dateLocale,
                      )}
                    </td>
                    <td className="py-3 pr-4">{log.ipAddress}</td>
                    <td className="py-3 pr-4">{log.country}</td>
                    <td className="py-3 pr-4">{log.loginMethod}</td>
                    <td className="py-3 pr-4">{log.device || "—"}</td>
                    <td className="py-3">
                      {log.isAdminLogin ? ta("yes") : ta("no")}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      <div className="py-4">
        <h3 className="flex items-center gap-2 text-lg font-semibold text-[var(--danger)] mb-4">
          <AlertTriangle size={18} aria-hidden="true" />
          {ta("deleteTitle")}
        </h3>
        <p className="text-sm text-slate-600 mb-4">{ta("deleteDescription")}</p>
        <Button variant="destructive" onClick={openDeleteModal}>
          {ta("deleteButton")}
        </Button>
      </div>
          <div className="py-4">
            <Button variant="outline" onClick={signOut} disabled={signingOut} className="min-h-11 gap-2">
              <LogOut size={16} aria-hidden="true" />{t('shell.logout')}
            </Button>
            {signOutError && <p role="alert" className="mt-2 text-sm text-[var(--danger)]">{t('settings.account.recovery.failed')}</p>}
          </div>
        </div>
      </Disclosure>

      <Disclosure name="account-settings" title={t('ux.notificationsAndIntegrations')}>
        <SettingsLinks links={[
          ['/settings/notifications', t('nav.notifications')],
          ['/settings/mcp', t('nav.mcp')],
          ['/settings/mcp-connections', t('nav.mcpConnections')],
          ['/settings/api-integration', t('nav.apiIntegration')],
        ]} />
      </Disclosure>

      <Disclosure name="account-settings" title={t('ux.dataAndAdmin')}>
        <SettingsLinks links={[
          ['/settings/export', t('nav.exportImport')],
          ...(profile?.isAdmin ? [['/settings/admin', t('nav.admin')] as const] : []),
        ]} icon={<KawaiiExportTrayIcon size={16} aria-hidden="true" />} />
      </Disclosure>

      <Modal
        open={deleteOpen}
        onClose={() => !deleting && setDeleteOpen(false)}
        title={ta("deleteModalTitle")}
      >
        <div className="space-y-4">
          <p className="text-sm text-red-600">{ta("deleteModalWarning")}</p>
          <Input
            label={ta("deleteEmailLabel", { email: profile?.email || "" })}
            type="email"
            value={deleteConfirmEmail}
            onChange={(e: React.ChangeEvent<HTMLInputElement>) =>
              setDeleteConfirmEmail(e.target.value)
            }
            placeholder={profile?.email || ""}
            autoComplete="off"
            autoFocus
          />
          {deleteMsg && <p className="text-sm text-red-500">{deleteMsg}</p>}
          <div className="flex justify-end gap-3 pt-2">
            <Button
              variant="outline"
              onClick={() => setDeleteOpen(false)}
              disabled={deleting}
            >
              {t("common.cancel")}
            </Button>
            <Button
              variant="destructive"
              onClick={confirmDeleteAccount}
              disabled={deleting}
            >
              {deleting ? ta("deleting") : ta("deletePermanently")}
            </Button>
          </div>
        </div>
      </Modal>
    </div>
  );
}

function SettingsLinks({ links, icon }: { links: ReadonlyArray<readonly [string, string]>; icon?: React.ReactNode }) {
  return (
    <ul className="[&>li+li]:border-t [&>li+li]:border-[var(--border)]">
      {links.map(([path, label]) => (
        <li key={path}>
          <Link href={path} className="nav-link min-h-11 gap-2">
            {icon}
            <span className="min-w-0 flex-1">{label}</span>
            <ChevronRight size={16} aria-hidden="true" className="rtl:rotate-180" />
          </Link>
        </li>
      ))}
    </ul>
  );
}
