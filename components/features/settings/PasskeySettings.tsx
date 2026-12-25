"use client";

import { Plus } from "lucide-react";
import { useCallback, useState } from "react";
import { client as webauthnClient } from "@passwordless-id/webauthn";
import { useT } from "@/components/i18n/I18nProvider";
import { Button } from "@/components/ui/button";
import { Field } from "@/components/ui/Field";
import { Sheet } from "@/components/ui/Sheet";
import { useToast } from "@/components/ui/Toast";
import { ApiResponseError, isUncertain } from "@/lib/clientApi";
import { passkeyBlocker } from "@/lib/loginProblem";
import { passkeyChallenge } from "@/lib/reauthClient";
import { useLast } from "../plan/parts";
import { ReauthGate, StepUpError, useReauth } from "./Reauth";
import type { Passkey, Profile } from "./account/safety";
import { send, useAct } from "./shared/act";
import type { Confirmation } from "./shared/Confirm";
import { readAgent } from "./shared/device";
import { Setting } from "./shared/list";
import { useWhen } from "./shared/when";

/** 先幫 Passkey 取名成建立它的裝置，之後可以自己改。 */
export function thisDevice(fallback: string) {
  return readAgent(navigator.userAgent, navigator.maxTouchPoints).system || fallback;
}

/** 新增 Passkey 的流程。已經有登入方式的人，登入太久時要先確認身分。摘要和清單的按鈕共用同一個。 */
export function useAddPasskey(profile: Profile, onChange: () => void) {
  const { t } = useT();
  const tp = useCallback((key: string, vars?: Record<string, string>) => t(`ui.settings.passkey.${key}`, vars), [t]);
  const toast = useToast();
  const reauth = useReauth();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  async function add() {
    if (busy || reauth.busy) return;
    setError("");
    const blocker = passkeyBlocker(window)?.name;
    if (blocker) return setError(tp(blocker === "insecure" || blocker === "address" ? blocker : "unsupported"));
    setBusy(true);
    let sent = false;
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
        user: { id: profile.id || issued.key, name: profile.email || "user", displayName: profile.displayName || profile.email || "user" },
        userVerification: "required",
        discoverable: "preferred",
        timeout: 60000,
      });
      sent = true;
      const deviceName = thisDevice(t("ui.settings.device.computer"));
      await send("POST", "/api/account/passkey/register", { registration, deviceName, challengeKey: issued.key });
      reauth.start("none");
      toast(tp("added", { name: deviceName }), "success");
      onChange();
    } catch (reason) {
      const name = (reason as Error)?.name;
      if (sent && isUncertain(reason)) { setError(tp("unsure")); onChange(); }
      else if (reason instanceof ApiResponseError) setError(reason.message.includes("Challenge") ? tp("expired") : reason.message);
      else if (reason instanceof TypeError) setError(t("ui.settings.offline"));
      else setError(tp(name === "InvalidStateError" ? "exists" : name === "NotAllowedError" || name === "AbortError" || name === "TimeoutError" ? "cancelled" : "failed"));
    } finally {
      setBusy(false);
    }
  }

  return { add, busy, error, reauth };
}

/** Passkey 清單的每一列。按了可以改名或刪除。 */
export function PasskeyRows({ passkeys, onOpen }: { passkeys: Passkey[]; onOpen: (passkey: Passkey) => void }) {
  const { t } = useT();
  const { day } = useWhen();
  return passkeys.map((passkey) => {
    // 伺服器只記世界標準時間的日期，台灣早上建立的會是前一天，所以不寫「今天」「昨天」。
    const made = /^\d{4}-\d{2}-\d{2}/.exec(passkey.createdAt ?? "")?.[0];
    return (
      <Setting
        key={passkey.id} name={passkey.deviceName || t("ui.settings.passkey.nameless")} onClick={() => onOpen(passkey)}
        hint={made ? `Passkey・${t("ui.settings.passkey.made", { day: day(made) })}` : "Passkey"}
      />
    );
  });
}

/** 新增的按鈕，加上確認身分與失敗的說明。 */
export default function AddPasskey({ flow }: { flow: ReturnType<typeof useAddPasskey> }) {
  const { t } = useT();
  const { add, busy, error, reauth } = flow;
  return (
    <>
      <StepUpError flush error={error} />
      <ReauthGate reauth={reauth}>
        <Button type="button" variant={reauth.step === "confirmed" ? "default" : "outline"} className="justify-self-start" onClick={add} loading={busy}>
          {reauth.step === "confirmed" ? t("settings.account.reauth.createPasskey") : <><Plus aria-hidden="true" />{t("ui.settings.passkey.add")}</>}
        </Button>
      </ReauthGate>
    </>
  );
}

/** 一把 Passkey：改名與刪除。最後一種登入方式不能刪，伺服器也會拒絕。 */
export function PasskeySheet({ passkey, last, onClose, onChange, onDelete }: {
  passkey: Passkey | null; last: boolean; onClose: () => void; onChange: () => void; onDelete: (item: Confirmation) => void;
}) {
  const shown = useLast(passkey);
  return shown && <Panel key={shown.id} {...{ passkey, shown, last, onClose, onChange, onDelete }} />;
}

function Panel({ passkey, shown, last, onClose, onChange, onDelete }: Parameters<typeof PasskeySheet>[0] & { shown: Passkey }) {
  const { t } = useT();
  const tp = (key: string, vars?: Record<string, string>) => t(`ui.settings.passkey.${key}`, vars);
  const toast = useToast();
  const [name, setName] = useState(shown.deviceName ?? "");
  const [missing, setMissing] = useState(false);
  const { busy, error, run } = useAct(onChange);
  const path = `/api/account/passkey/${encodeURIComponent(shown.id)}`;
  const label = shown.deviceName || tp("nameless");
  const save = async () => {
    if (!name.trim()) return setMissing(true);
    if (!await run(() => send("PUT", path, { deviceName: name.trim() }))) return;
    toast(tp("renamed"), "success");
    onClose();
    onChange();
  };
  const remove = () => {
    onClose();
    onDelete({
      title: tp("deleteTitle", { name: label }), action: tp("delete"), danger: true,
      effects: [tp("effectLogin"), tp("effectDevices"), tp("effectLocal")],
      blocked: last ? tp("lastBlocked") : undefined,
      // 別處已經刪掉的當成刪好了。
      run: () => send("DELETE", path).catch((reason) => { if (!(reason instanceof ApiResponseError && reason.status === 404)) throw reason; }),
      done: tp("deleted", { name: label }), onDone: onChange, onUnsure: onChange, focusAfter: "sign-in-methods",
    });
  };
  return (
    <Sheet
      open={passkey !== null} onOpenChange={(open) => { if (!open && !busy) onClose(); }} title={label} description={tp("sheetHint")}
      footer={(
        <>
          <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={busy} onClick={remove}>{tp("delete")}</Button>
          <Button type="submit" form="passkey-name" loading={busy}>{tp("save")}</Button>
        </>
      )}
    >
      <form id="passkey-name" noValidate className="grid gap-4" onSubmit={(event) => { event.preventDefault(); void save(); }}>
        <Field label={tp("name")} hint={tp("nameHint")} value={name} maxLength={60} autoComplete="off" disabled={busy} error={missing ? tp("nameNeeded") : undefined} onChange={(event) => { setName(event.target.value); setMissing(false); }} />
        <StepUpError flush error={error} />
      </form>
    </Sheet>
  );
}
