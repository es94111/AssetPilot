"use client";

import { useState } from "react";
import { StepUpError } from "@/components/features/settings/Reauth";
import { useT } from "@/components/i18n/I18nProvider";
import { Button } from "@/components/ui/button";
import Modal from "@/components/ui/Modal";
import { apiPut } from "@/lib/clientApi";
import { ReauthNeeded, confirmIdentity } from "@/lib/reauthClient";

export type Role = "user" | "readonly" | "super";
const RANK: Record<Role, number> = { user: 0, readonly: 1, super: 2 };
const PROTECTED: Record<string, string> = {
  last_admin_protected: "admin.roleChange.lastAdmin",
  last_super_admin_protected: "admin.roleChange.lastSuperAdmin",
};

export interface RoleChange { userId: string; email: string; from: Role; to: Role }

/**
 * 調整使用者角色前的確認。權限提高時還要確認身分，Safari 只在按下按鈕時顯示 Passkey 提示，
 * 所以用對話框的按鈕，不用瀏覽器的 confirm()。
 */
export default function RoleChangeDialog({ change, onClose, onSaved }: { change: RoleChange; onClose: () => void; onSaved: () => void }) {
  const { t } = useT();
  const [error, setError] = useState<string | ReauthNeeded>("");
  const [saving, setSaving] = useState(false);

  async function apply() {
    setSaving(true);
    setError("");
    try {
      if (RANK[change.to] > RANK[change.from]) await confirmIdentity();
      await apiPut(`/api/admin/users/${change.userId}`, {
        isAdmin: change.to !== "user",
        adminRole: change.to === "readonly" ? "readonly" : "super",
      });
      onSaved();
    } catch (failure) {
      const { message } = failure as Error;
      if (failure instanceof ReauthNeeded) setError(failure);
      else setError(PROTECTED[message] ? t(PROTECTED[message]) : message);
      setSaving(false);
    }
  }

  return (
    <Modal open onClose={() => { if (!saving) onClose(); }} title={t("admin.roleChange.title")}>
      <div className="space-y-4 pt-4">
        <p className="break-all text-sm">
          {t("admin.roleChange.question", { email: change.email, role: t(`admin.roleChange.${change.to}`) })}
        </p>
        <StepUpError error={error} returnTo="/settings/admin?tab=users" />
        <div className="flex justify-end gap-3">
          <Button variant="outline" onClick={onClose} disabled={saving}>{t("common.cancel")}</Button>
          <Button onClick={apply} disabled={saving}>{t("common.confirm")}</Button>
        </div>
      </div>
    </Modal>
  );
}
