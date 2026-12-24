// @ts-nocheck
import { NextResponse } from "next/server";
import { requireAdmin } from "../../../../../lib/apiHelpers";
import { getDB, queryOne, saveDB } from "../../../../../lib/db";
import {
  deleteUserCompletely,
  LedgerOwnershipTransferRequiredError,
} from "../../../../../lib/userDeletion";
import { auditSensitiveAction } from "../../../../../lib/auditHelpers";
import { rejectWithoutReauth } from "../../../../../lib/reauth";
import {
  resolveAdminRoleUpdate,
  displayAdminRole,
} from "../../../../../lib/adminSafeUpdates";

export async function PUT(request, { params }) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;

  let body;
  try {
    body = await request.json();
  } catch {
    body = {};
  }
  if (typeof body?.isAdmin !== "boolean") {
    return NextResponse.json(
      { error: "缺少 isAdmin（需為布林值）" },
      { status: 400 },
    );
  }
  const nextIsAdmin = body.isAdmin;

  const user = queryOne(
    "SELECT id, email, is_admin, admin_role FROM users WHERE id = ?",
    [id],
  );
  if (!user)
    return NextResponse.json({ error: "使用者不存在" }, { status: 404 });

  // 管理員層級：明確提供時必須嚴格為 readonly／super；省略時保留既有管理員原層級，
  // 一般使用者升管理員只給最低權限 readonly，絕不預設 super；非管理員存空字串。
  const roleUpdate = resolveAdminRoleUpdate({
    isAdmin: nextIsAdmin,
    adminRoleProvided: Object.prototype.hasOwnProperty.call(body, "adminRole"),
    adminRole: body?.adminRole,
    currentIsAdmin: !!user.is_admin,
    currentAdminRole: user.admin_role,
  });
  if (!roleUpdate.ok) {
    return NextResponse.json({ error: roleUpdate.error }, { status: 400 });
  }
  const nextAdminRole = roleUpdate.adminRole;
  const oldRole = !user.is_admin
    ? "user"
    : String(user.admin_role || "super").toLowerCase() === "readonly"
      ? "readonly"
      : "super";

  // 偷到舊登入的人若能直接升自己的帳號，本人撤銷登入也沒有用，所以權限提高時要先確認身分。
  const rank = { user: 0, readonly: 1, super: 2 };
  if (rank[nextIsAdmin ? nextAdminRole : "user"] > rank[oldRole]) {
    const denied = await rejectWithoutReauth(auth, {}, request.headers);
    if (denied) return denied;
  }

  // 撤銷最後一位管理員會讓系統失去管理者，比照 DELETE 的保護。
  if (user.is_admin && !nextIsAdmin) {
    const adminCount =
      queryOne("SELECT COUNT(*) AS cnt FROM users WHERE is_admin = 1")?.cnt ||
      0;
    if (adminCount <= 1) {
      return NextResponse.json(
        { error: "last_admin_protected" },
        { status: 400 },
      );
    }
  }

  // 將最後一位「超級管理員」降為一般管理員，會使系統再也無人能執行變更操作，需阻擋。
  if (user.is_admin && (!nextIsAdmin || nextAdminRole === "readonly")) {
    const superCount =
      queryOne(
        "SELECT COUNT(*) AS cnt FROM users WHERE is_admin = 1 AND COALESCE(LOWER(admin_role), 'super') <> 'readonly'",
      )?.cnt || 0;
    const targetWasSuper =
      queryOne(
        "SELECT COUNT(*) AS cnt FROM users WHERE id = ? AND is_admin = 1 AND COALESCE(LOWER(admin_role), 'super') <> 'readonly'",
        [id],
      )?.cnt || 0;
    if (targetWasSuper && superCount <= 1) {
      return NextResponse.json(
        { error: "last_super_admin_protected" },
        { status: 400 },
      );
    }
  }

  const db = getDB();
  db.run("UPDATE users SET is_admin = ?, admin_role = ? WHERE id = ?", [
    nextIsAdmin ? 1 : 0,
    nextAdminRole,
    id,
  ]);
  saveDB();

  const newRole = nextIsAdmin ? nextAdminRole : "user";
  // 敏感操作：變更使用者權限／角色（提升或降級管理員）。詳記舊→新角色。
  auditSensitiveAction(request, auth, {
    action: "admin.user.role_change",
    metadata: {
      target_user_id: id,
      target_email: user.email || "",
      was_admin: !!user.is_admin,
      is_admin: nextIsAdmin,
      old_role: oldRole,
      new_role: newRole,
      self: auth.userId === id,
    },
  });

  const updated = queryOne(
    "SELECT id, email, display_name, created_at, google_id, is_admin, admin_role FROM users WHERE id = ?",
    [id],
  );
  const updatedIsSuper =
    !!updated.is_admin &&
    String(updated.admin_role || "super").toLowerCase() !== "readonly";
  return NextResponse.json({
    id: updated.id,
    email: updated.email,
    displayName: updated.display_name,
    createdAt: updated.created_at,
    googleId: updated.google_id || "",
    hasPassword: false,
    isAdmin: !!updated.is_admin,
    adminRole: displayAdminRole(!!updated.is_admin, updated.admin_role),
    isSuperAdmin: updatedIsSuper,
  });
}

export async function DELETE(request, { params }) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;
  // 刪除無法復原，偷到舊登入的人不能清掉所有人的資料。
  const denied = await rejectWithoutReauth(auth, {}, request.headers);
  if (denied) return denied;

  const { id } = await params;

  const user = queryOne(
    "SELECT id, email, is_admin, admin_role FROM users WHERE id = ?",
    [id],
  );
  if (!user)
    return NextResponse.json({ error: "使用者不存在" }, { status: 404 });

  if (user.is_admin) {
    const adminCount =
      queryOne("SELECT COUNT(*) AS cnt FROM users WHERE is_admin = 1")?.cnt ||
      0;
    if (adminCount <= 1) {
      return NextResponse.json(
        { error: "last_admin_protected" },
        { status: 400 },
      );
    }
  }

  // 完整刪除：所有 user_id 關聯資料表 + 交易憑證照片實體檔案（本機/S3）+ 全域引用。
  // 與自助刪除帳號共用同一流程，避免漏表。
  try {
    await deleteUserCompletely(id);
  } catch (error) {
    if (error instanceof LedgerOwnershipTransferRequiredError) {
      return NextResponse.json({ error: error.message }, { status: 409 });
    }
    throw error;
  }
  saveDB();

  // 敏感操作：刪除帳號（含其所有資料）。
  auditSensitiveAction(request, auth, {
    action: "admin.user.delete",
    metadata: {
      target_user_id: id,
      target_email: user.email || "",
      was_admin: !!user.is_admin,
    },
  });

  return NextResponse.json({ ok: true });
}
