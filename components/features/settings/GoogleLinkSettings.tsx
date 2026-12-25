"use client";

import Script from "next/script";
import { useState } from "react";
import { useT } from "@/components/i18n/I18nProvider";
import { Button } from "@/components/ui/button";
import { Row } from "@/components/ui/Row";
import { useToast } from "@/components/ui/Toast";
import { GOOGLE_SCRIPT, requestGoogleCode } from "@/lib/googleCodeClient";
import { GoogleCodeError } from "@/lib/loginProblem";
import { ReauthNeeded } from "@/lib/reauthClient";
import { ReauthGate, StepUpError, useReauth } from "./Reauth";
import { googleOpen, type LoginConfig } from "./account/safety";
import { send, useAct } from "./shared/act";
import type { Confirmation } from "./shared/Confirm";

/** 帳號設定的 Google 綁定。更換時要先解除，解除會確認還留有 Passkey。 */
export default function GoogleLinkSettings({ linked: known, config, configFailed, onlyMethod, onChange, onConfirm }: {
  linked: boolean;
  /** null 代表還沒讀到。 */
  config: LoginConfig | null;
  configFailed: boolean;
  /** Google 是唯一的登入方式。 */
  onlyMethod: boolean;
  onChange: () => void;
  onConfirm: (item: Confirmation) => void;
}) {
  const { t } = useT();
  const tm = (key: string) => t(`ui.settings.methods.${key}`);
  const toast = useToast();
  const reauth = useReauth();
  // 伺服器回答成功就先照新的樣子顯示，不等帳號資料重新讀完。
  const [changed, setChanged] = useState<boolean | null>(null);
  const linked = changed ?? known;
  const { busy, error, run } = useAct(onChange);
  const clientId = config && googleOpen(config) ? config.googleClientId : null;

  const link = async (id: string) => {
    let asked = false;
    const done = await run(async () => {
      try {
        const code = await requestGoogleCode(id, t, { link: true });
        await send("POST", "/api/account/link-google", code);
      } catch (reason) {
        if (!(reason instanceof ReauthNeeded)) throw reason instanceof GoogleCodeError ? new Error(reason.message || tm("linkFailed")) : reason;
        // 先確認身分，還沒有打開 Google 視窗。
        reauth.start(reason.kind);
        asked = true;
      }
    });
    if (!done || asked) return;
    reauth.start("none");
    setChanged(true);
    toast(tm("linked"), "success");
    onChange();
  };

  const unlink = () => onConfirm({
    title: tm("unlinkTitle"), action: tm("unlink"), danger: true,
    effects: [tm("unlinkEffects.login"), tm("unlinkEffects.keep"), tm("unlinkEffects.again")],
    blocked: onlyMethod ? tm("unlinkBlocked") : undefined,
    run: () => send("DELETE", "/api/account/settings/google"),
    done: tm("unlinked"), onDone: () => { setChanged(false); onChange(); }, onUnsure: onChange, focusAfter: "sign-in-methods",
  });

  const status = linked ? (config && !clientId ? "googleIdle" : "googleOn") : clientId || (!config && !configFailed) ? "googleOff" : config ? "googleClosed" : "googleUnread";
  const asking = reauth.step !== "none";
  return (
    <li>
      {!linked && clientId && <Script src={GOOGLE_SCRIPT} strategy="afterInteractive" />}
      <Row
        title="Google" detail={tm(status)}
        amount={linked ? <Button type="button" variant="outline" size="sm" onClick={unlink}>{tm("unlink")}</Button>
          : clientId && !asking ? <Button type="button" variant="outline" size="sm" loading={busy} onClick={() => link(clientId)}>{tm("link")}</Button> : undefined}
      />
      {!linked && clientId && (asking || error) && (
        <div className="grid gap-3 px-(--pad) pb-3">
          <StepUpError flush error={error} />
          {asking && <ReauthGate reauth={reauth}><Button type="button" loading={busy} onClick={() => link(clientId)}>{tm("link")}</Button></ReauthGate>}
        </div>
      )}
    </li>
  );
}
