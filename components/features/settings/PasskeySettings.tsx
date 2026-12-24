"use client";

import { useCallback, useEffect, useState } from "react";
import { client as webauthnClient } from "@passwordless-id/webauthn";
import { KawaiiLockHeartIcon } from "@/components/icons/KawaiiIcons";
import { useT } from "@/components/i18n/I18nProvider";
import { Button } from "@/components/ui/button";
import { apiDelete, apiGet, apiPost } from "@/lib/clientApi";
import { passkeyChallenge } from "@/lib/reauthClient";
import { ReauthGate, useReauth } from "./Reauth";

type Passkey = { id: string; deviceName?: string | null };
type Profile = { id?: string; email?: string; displayName?: string } | null;

/** 帳號設定的 Passkey 管理。已經有登入方式的人，登入太久時要先確認身分才能新增。 */
export default function PasskeySettings({ profile }: { profile: Profile }) {
  const { t } = useT();
  const ta = (key: string) => t(`settings.account.${key}`);
  const [passkeys, setPasskeys] = useState<Passkey[]>([]);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const reauth = useReauth();

  const load = useCallback(async () => {
    try {
      const res = await apiGet("/api/account/passkeys");
      setPasskeys(res.passkeys || []);
    } catch {}
    setLoading(false);
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  async function remove(id: string) {
    if (!confirm(ta("messages.deletePasskeyConfirm"))) return;
    try {
      await apiDelete(`/api/account/passkey/${encodeURIComponent(id)}`);
      await load();
    } catch (e: any) {
      alert(e.message);
    }
  }

  function deviceName() {
    const agent = navigator.userAgent;
    if (agent.includes("iPhone") || agent.includes("iPad")) return "iPhone/iPad";
    return ta(agent.includes("Android") ? "messages.androidDevice" : "messages.computerDevice");
  }

  async function add() {
    setError("");
    if (!webauthnClient.isAvailable()) {
      setError(ta("messages.passkeyUnsupported"));
      return;
    }
    setBusy(true);
    try {
      const issued = await passkeyChallenge();
      if (issued.reauth !== "none") {
        reauth.start(issued.reauth);
        // 這次按下按鈕直接用來確認身分，取消的話畫面上還有按鈕可以再試。
        if (issued.reauth === "passkey") await reauth.confirm(issued);
        return;
      }
      const registration = await webauthnClient.register({
        challenge: issued.challenge,
        user: {
          id: profile?.id || issued.key,
          name: profile?.email || "user",
          displayName: profile?.displayName || profile?.email || "user",
        },
        userVerification: "required",
        discoverable: "preferred",
        timeout: 60000,
      });
      await apiPost("/api/account/passkey/register", {
        registration,
        deviceName: deviceName(),
        challengeKey: issued.key,
      });
      reauth.start("none");
      await load();
    } catch (e: any) {
      setError(e.message || ta("messages.passkeyRegisterFailed"));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="py-4">
      <h3 className="flex items-center gap-2 text-lg font-semibold mb-4">
        <KawaiiLockHeartIcon size={18} aria-hidden="true" />
        {ta("passkeyTitle")}
      </h3>
      {error && <div role="alert" className="text-red-500 text-sm mb-4">{error}</div>}
      {loading && <p className="text-slate-500">{t("common.loading")}</p>}
      {!loading && passkeys.length === 0 && (
        <p className="text-[var(--text-secondary)] text-sm">{ta("noPasskeys")}</p>
      )}
      <div className="space-y-2 mb-4">
        {passkeys.map((passkey) => (
          <div
            key={passkey.id}
            className="flex items-center justify-between p-3 border border-[var(--border)] bg-[var(--surface)] rounded-xl"
          >
            <span className="font-medium text-sm">{passkey.deviceName || "Passkey"}</span>
            <Button
              variant="ghost"
              size="icon"
              onClick={() => remove(passkey.id)}
              className="text-red-500 hover:text-red-700"
            >
              ✕
            </Button>
          </div>
        ))}
      </div>
      <ReauthGate reauth={reauth}>
        <Button onClick={add} disabled={busy}>
          {ta(reauth.step === "confirmed" ? "reauth.createPasskey" : "addPasskey")}
        </Button>
      </ReauthGate>
    </div>
  );
}
