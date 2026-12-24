"use client";

import { useState } from "react";
import { StepUpError } from "@/components/features/settings/Reauth";
import { useT } from "@/components/i18n/I18nProvider";
import { Button } from "@/components/ui/button";
import Modal from "@/components/ui/Modal";
import { ApiResponseError, apiDelete, apiPut } from "@/lib/clientApi";
import { ReauthNeeded, confirmIdentity } from "@/lib/reauthClient";

export type Role = "user" | "readonly" | "super";
const RANK: Record<Role, number> = { user: 0, readonly: 1, super: 2 };
const PROTECTED: Record<string, string> = { last_admin_protected: "lastAdmin", last_super_admin_protected: "lastSuperAdmin" };

/** 沒有 to 代表刪除這個人。 */
export interface UserChange { userId: string; email: string; from: Role; to?: Role }

/**
 * 調整角色或刪除使用者前的確認。提高權限與刪除還要確認身分，Safari 只在按下按鈕時顯示 Passkey 提示，
 * 所以用對話框的按鈕，不用瀏覽器的 confirm()。warning 是做完之後要管理員另外處理的事。
 */
export default function UserChangeDialog({ change, onClose, onSaved }: { change: UserChange; onClose: () => void; onSaved: (warning?: string) => void }) {
  const { t } = useT();
  const [error, setError] = useState<string | ReauthNeeded>("");
  const [saving, setSaving] = useState(false);
  const { to } = change;
  const ta = (key: string, vars?: Record<string, string>) => t(`admin.${to ? "roleChange" : "userDelete"}.${key}`, vars);

  async function apply() {
    setSaving(true);
    setError("");
    try {
      if (!to || RANK[to] > RANK[change.from]) await confirmIdentity();
      const url = `/api/admin/users/${change.userId}`;
      if (to) await apiPut(url, { isAdmin: to !== "user", adminRole: to === "readonly" ? "readonly" : "super" });
      onSaved(to ? undefined : (await apiDelete(url))?.warning);
    } catch (failure) {
      const reason = failure instanceof ApiResponseError ? PROTECTED[failure.code] : undefined;
      if (failure instanceof ReauthNeeded) setError(failure);
      else setError(reason ? ta(reason) : (failure as Error).message);
      setSaving(false);
    }
  }

  return (
    <Modal open onClose={() => { if (!saving) onClose(); }} title={ta("title")}>
      <div className="space-y-4 pt-4">
        <p className="break-all text-sm">
          {ta("question", { email: change.email, role: to ? t(`admin.roleChange.${to}`) : "" })}
        </p>
        <StepUpError error={error} returnTo="/settings/admin?tab=users" />
        <div className="flex justify-end gap-3">
          <Button variant="outline" onClick={onClose} disabled={saving}>{t("common.cancel")}</Button>
          <Button variant={to ? "default" : "destructive"} onClick={apply} disabled={saving}>{to ? t("common.confirm") : ta("title")}</Button>
        </div>
      </div>
    </Modal>
  );
}
