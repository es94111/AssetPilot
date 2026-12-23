"use client";

import { useState } from "react";
import Script from "next/script";
import { useT } from "@/components/i18n/I18nProvider";
import { Button } from "@/components/ui/button";
import { useApiData } from "@/hooks/useApiData";
import { apiDelete, apiGet, apiPost } from "@/lib/clientApi";
import { GOOGLE_SCRIPT, requestGoogleCode } from "@/lib/googleCodeClient";
import { ReauthNeeded } from "@/lib/reauthClient";
import type { WebLoginConfig } from "@/lib/webLoginConfig";
import { ReauthGate, useReauth } from "./Reauth";

const loadConfig = (): Promise<WebLoginConfig> => apiGet("/api/config");

/** 帳號設定的 Google 綁定。更換時要先解除，解除會確認還留有 Passkey。 */
export default function GoogleLinkSettings({ linked, onChange }: { linked: boolean; onChange: (linked: boolean) => void }) {
  const { t } = useT();
  const ta = (key: string) => t(`settings.account.${key}`);
  const [busy, setBusy] = useState(false);
  const reauth = useReauth();
  const [message, setMessage] = useState({ text: "", error: false });
  const { data: config, error: configError } = useApiData(loadConfig);
  const clientId = config?.googleCodeFlow ? config.googleClientId : null;

  async function run(action: () => Promise<void>, done: string, failed: string) {
    setMessage({ text: "", error: false });
    setBusy(true);
    try {
      await action();
      setMessage({ text: ta(done), error: false });
      reauth.start("none");
      onChange(!linked);
    } catch (error) {
      if (error instanceof ReauthNeeded) return reauth.start(error.kind);
      setMessage({ text: (error instanceof Error && error.message) || ta(failed), error: true });
    } finally {
      setBusy(false);
    }
  }

  const link = (id: string) =>
    run(
      async () => {
        await apiPost("/api/account/link-google", await requestGoogleCode(id, t, { link: true }));
      },
      "messages.googleLinked",
      "messages.googleLinkFailed",
    );
  const unlink = () =>
    run(
      async () => {
        await apiDelete("/api/account/settings/google");
      },
      "messages.googleUnlinked",
      "messages.googleUnlinkFailed",
    );

  return (
    <div className="py-4">
      {!linked && clientId && <Script src={GOOGLE_SCRIPT} strategy="afterInteractive" />}
      <h3 className="text-lg font-semibold mb-4">{ta("googleTitle")}</h3>
      <p className="text-sm text-slate-500 mb-4">
        {ta("statusPrefix")}
        {linked ? ta("linkedGoogle") : ta("notLinkedGoogle")}
      </p>
      {linked ? (
        <>
          <p className="text-sm text-slate-500 mb-4">{ta("googleSwitchHint")}</p>
          <Button variant="outline" onClick={unlink} disabled={busy}>
            {ta("unlink")}
          </Button>
        </>
      ) : clientId ? (
        <ReauthGate reauth={reauth}>
          <Button onClick={() => link(clientId)} disabled={busy}>
            {ta("linkGoogle")}
          </Button>
        </ReauthGate>
      ) : (
        Boolean(config || configError) && (
          <p className="text-sm text-slate-500">
            {config ? ta("googleUnavailable") : t("auth.configFailed")}
          </p>
        )
      )}
      {message.text && (
        <p
          role={message.error ? "alert" : "status"}
          className={`text-sm mt-3 ${message.error ? "text-[var(--danger)]" : "text-slate-600"}`}
        >
          {message.text}
        </p>
      )}
    </div>
  );
}
