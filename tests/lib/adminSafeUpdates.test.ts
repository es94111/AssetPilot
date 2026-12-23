// tests/lib/adminSafeUpdates.test.ts — 管理員端點省略欄位安全語意回歸測試。
// 純函式部分不需 DATABASE_URL；整合部分比照 lineRetirement.test.ts，
// 無 DATABASE_URL 時略過。
import assert from "node:assert/strict";
import { test } from "node:test";
import { NextRequest } from "next/server";
import {
  resolveAdminRoleUpdate,
  displayAdminRole,
  parseSystemSettingsUpdate,
  parseLegacyReportScheduleUpdate,
} from "../../lib/adminSafeUpdates";

test("adminRole 省略時絕不預設 super", () => {
  // 一般使用者升管理員、省略 adminRole：只得最低權限 readonly。
  assert.deepEqual(
    resolveAdminRoleUpdate({
      isAdmin: true,
      adminRoleProvided: false,
      currentIsAdmin: false,
      currentAdminRole: "super", // 歷史潛伏值不得被沿用
    }),
    { ok: true, adminRole: "readonly" },
  );
  // 既有 readonly 管理員省略 adminRole：仍為 readonly。
  assert.deepEqual(
    resolveAdminRoleUpdate({
      isAdmin: true,
      adminRoleProvided: false,
      currentIsAdmin: true,
      currentAdminRole: "readonly",
    }),
    { ok: true, adminRole: "readonly" },
  );
  // 既有 super 管理員省略 adminRole：保留 super（不被降級、也不需重申）。
  assert.deepEqual(
    resolveAdminRoleUpdate({
      isAdmin: true,
      adminRoleProvided: false,
      currentIsAdmin: true,
      currentAdminRole: "super",
    }),
    { ok: true, adminRole: "super" },
  );
  // 降為非管理員：admin_role 清空，不留潛伏 super。
  assert.deepEqual(
    resolveAdminRoleUpdate({
      isAdmin: false,
      adminRoleProvided: false,
      currentIsAdmin: true,
      currentAdminRole: "super",
    }),
    { ok: true, adminRole: "" },
  );
});

test("adminRole 明確提供時嚴格驗證", () => {
  assert.deepEqual(
    resolveAdminRoleUpdate({
      isAdmin: true,
      adminRoleProvided: true,
      adminRole: "SUPER",
      currentIsAdmin: false,
      currentAdminRole: "",
    }),
    { ok: true, adminRole: "super" },
  );
  assert.deepEqual(
    resolveAdminRoleUpdate({
      isAdmin: false,
      adminRoleProvided: true,
      adminRole: "super",
      currentIsAdmin: true,
      currentAdminRole: "super",
    }),
    { ok: true, adminRole: "" },
  );
  for (const invalid of ["admin", "", "readonly ", " superx", 1, null, true]) {
    // 注意："readonly " 去空白後合法，故不在此列以外的預期中處理。
    const result = resolveAdminRoleUpdate({
      isAdmin: true,
      adminRoleProvided: true,
      adminRole: invalid,
      currentIsAdmin: false,
      currentAdminRole: "",
    });
    if (invalid === "readonly ") {
      assert.deepEqual(result, { ok: true, adminRole: "readonly" });
    } else {
      assert.equal(result.ok, false, `adminRole=${String(invalid)} 應被拒絕`);
    }
  }
});

test("非管理員的 adminRole 顯示為空字串而非 super", () => {
  assert.equal(displayAdminRole(false, "super"), "");
  assert.equal(displayAdminRole(false, ""), "");
  assert.equal(displayAdminRole(false, null), "");
  assert.equal(displayAdminRole(true, "readonly"), "readonly");
  assert.equal(displayAdminRole(true, "super"), "super");
});

test("system-settings 只解析明確提供的欄位", () => {
  const only = parseSystemSettingsUpdate({ stockAutoUpdateEnabled: false });
  assert.equal(only.ok, true);
  if (only.ok) {
    assert.deepEqual(only.providedFields, ["stockAutoUpdateEnabled"]);
    assert.equal("publicRegistration" in only.updates, false);
    assert.equal("allowedRegistrationEmails" in only.updates, false);
    assert.equal("adminIpAllowlist" in only.updates, false);
  }
  // 空 body／無已知欄位／非物件：拒絕，避免假成功。
  for (const body of [{}, { unknownField: 1 }, null, [], "x"]) {
    assert.equal(parseSystemSettingsUpdate(body).ok, false);
  }
  // 型別錯誤：拒絕。
  for (const body of [
    { publicRegistration: "yes" },
    { publicRegistration: 1 },
    { stockAutoUpdateEnabled: "false" },
    { allowedRegistrationEmails: [123] },
    { allowedRegistrationEmails: 123 },
    { adminIpAllowlist: [null] },
    { routeAuditMode: "verbose" },
    { transactionPhotoStorage: "ftp" },
    { transactionPhotoMaxBytes: -1 },
    { transactionPhotoMaxBytes: 1.5 },
    { stockAutoUpdateIntervalMin: 0 },
    { stockAutoUpdateIntervalMin: 1441 },
    { stockAutoUpdateIntervalMin: "10" },
  ]) {
    assert.equal(
      parseSystemSettingsUpdate(body).ok,
      false,
      `${JSON.stringify(body)} 應被拒絕`,
    );
  }
  // UI 格式（字串陣列）與換行分隔字串皆可。
  assert.equal(
    parseSystemSettingsUpdate({
      publicRegistration: true,
      allowedRegistrationEmails: ["a@example.test"],
      adminIpAllowlist: "203.0.113.10",
    }).ok,
    true,
  );
});

test("legacy report-schedule 省略欄位保留現值", () => {
  const current = {
    freq: "daily" as const,
    hour: 9,
    weekday: 1,
    dayOfMonth: 1,
    userIds: ["u1", "u2"],
  };
  const onlyHour = parseLegacyReportScheduleUpdate({ hour: 10 }, current, 50);
  assert.equal(onlyHour.ok, true);
  if (onlyHour.ok) {
    assert.equal(onlyHour.userIdsProvided, false);
    assert.deepEqual(onlyHour.next, { ...current, hour: 10 });
  }
  const explicit = parseLegacyReportScheduleUpdate(
    { freq: "daily", userIds: ["u1"] },
    current,
    50,
  );
  assert.equal(explicit.ok, true);
  if (explicit.ok) assert.equal(explicit.userIdsProvided, true);
  // 明確 off 保留既有語意。
  const off = parseLegacyReportScheduleUpdate({ freq: "off" }, current, 50);
  assert.equal(off.ok, true);
  if (off.ok) assert.deepEqual(off.next.userIds, ["u1", "u2"]);
  for (const body of [
    {},
    { unknownField: 1 },
    { freq: "hourly" },
    { freq: "DAILY" },
    { hour: 24 },
    { hour: -1 },
    { hour: 1.5 },
    { hour: "9" },
    { weekday: 7 },
    { dayOfMonth: 0 },
    { dayOfMonth: 29 },
    { userIds: "u1" },
    { userIds: [123] },
    null,
  ]) {
    assert.equal(
      parseLegacyReportScheduleUpdate(body, current, 50).ok,
      false,
      `${JSON.stringify(body)} 應被拒絕`,
    );
  }
});

if (!process.env.DATABASE_URL) {
  test("admin safe updates PostgreSQL integration", { skip: "未設定 DATABASE_URL" }, () => {});
} else {
  test("admin safe partial updates integration", async (t) => {
    const { initDB, getDB, queryOne } = await import("../../lib/db");
    const { ensurePersonalLedger } = await import("../../lib/ledgerContext");
    const { createLoginSession } = await import("../../lib/sessionHelpers");
    const adminUser = await import("../../app/api/admin/users/[id]/route");
    const adminSettings = await import("../../app/api/admin/system-settings/route");
    const legacyBatch = await import("../../app/api/admin/report-schedule/route");

    await initDB();
    const db = getDB();
    const prefix = "admin-safe-" + crypto.randomUUID();
    const superActor = prefix + "-super";
    const readonlyActor = prefix + "-readonly-actor";
    const targetReadonly = prefix + "-target-readonly";
    const targetPlain = prefix + "-target-plain";
    const otherUser = prefix + "-other";
    const allIds = [superActor, readonlyActor, targetReadonly, targetPlain, otherUser];
    const configBefore = queryOne("SELECT * FROM system_settings WHERE id = 1")!;
    const insertUser = (id: string, isAdmin: number, role: string) =>
      db.run(
        "INSERT INTO users (id, email, password_hash, display_name, is_admin, admin_role) VALUES (?, ?, '', 'Test', ?, ?)",
        [id, id + "@example.test", isAdmin, role],
      );
    try {
      insertUser(superActor, 1, "super");
      insertUser(readonlyActor, 1, "readonly");
      insertUser(targetReadonly, 1, "readonly");
      insertUser(targetPlain, 0, "super"); // 歷史潛伏值
      insertUser(otherUser, 0, "");
      ensurePersonalLedger(superActor);
      ensurePersonalLedger(readonlyActor);
      const superSession = createLoginSession(superActor, 0, {});
      const readonlySession = createLoginSession(readonlyActor, 0, {});
      const request = (path: string, token: string, body?: unknown) =>
        new NextRequest("http://localhost" + path, {
          method: "PUT",
          headers: {
            cookie: "authToken=" + token,
            "content-type": "application/json",
            origin: "http://localhost",
            "x-forwarded-for": "203.0.113.10",
          },
          body: body === undefined ? undefined : JSON.stringify(body),
        });
      const putUser = (token: string, id: string, body: unknown) =>
        adminUser.PUT(request("/api/admin/users/" + id, token, body), {
          params: Promise.resolve({ id }),
        });
      const roleOf = (id: string) =>
        queryOne("SELECT is_admin, admin_role FROM users WHERE id = ?", [id]);

      await t.test("readonly 管理員 PUT 被 403 且不改資料", async () => {
        const res = await putUser(readonlySession.token, targetPlain, { isAdmin: true });
        assert.equal(res.status, 403);
        assert.equal(roleOf(targetPlain)?.is_admin, 0);
      });

      await t.test("登入超過五分鐘時，權限提高要先確認身分，降級不用", async () => {
        const old = createLoginSession(superActor, 0, {});
        db.run("UPDATE login_sessions SET login_at = login_at - 300001 WHERE id = ?", [old.sessionId]);
        db.run("INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm, created_at) VALUES (?, ?, 'k', 'ES256', '2026-12-24')", [superActor, superActor]);
        try {
          for (const [id, body] of [
            [otherUser, { isAdmin: true }], [otherUser, { isAdmin: true, adminRole: "super" }], [targetReadonly, { isAdmin: true, adminRole: "super" }],
          ] as const) {
            const before = roleOf(id);
            const res = await putUser(old.token, id, body);
            assert.deepEqual([res.status, (await res.json()).reauth], [403, "passkey"]);
            assert.deepEqual(roleOf(id), before);
          }
          assert.equal((await putUser(old.token, targetReadonly, { isAdmin: true, adminRole: "readonly" })).status, 200);
          assert.equal((await putUser(old.token, otherUser, { isAdmin: false })).status, 200);
        } finally {
          db.run("DELETE FROM passkey_credentials WHERE user_id = ?", [superActor]);
        }
      });

      await t.test("省略 adminRole 不提升權限", async () => {
        // 既有 readonly 目標省略 adminRole 仍 readonly。
        let res = await putUser(superSession.token, targetReadonly, { isAdmin: true });
        assert.equal(res.status, 200);
        assert.equal((await res.json()).adminRole, "readonly");
        assert.equal(roleOf(targetReadonly)?.admin_role, "readonly");
        // 一般使用者省略 adminRole 升管理員只得 readonly。
        res = await putUser(superSession.token, targetPlain, { isAdmin: true });
        assert.equal(res.status, 200);
        const body = await res.json();
        assert.equal(body.adminRole, "readonly");
        assert.equal(body.isSuperAdmin, false);
        assert.equal(roleOf(targetPlain)?.admin_role, "readonly");
        // 無效 adminRole 回 400 且不變。
        res = await putUser(superSession.token, targetPlain, {
          isAdmin: true,
          adminRole: "admin",
        });
        assert.equal(res.status, 400);
        assert.equal(roleOf(targetPlain)?.admin_role, "readonly");
        // 降為非管理員清空 admin_role，回應不顯示 super。
        res = await putUser(superSession.token, targetPlain, { isAdmin: false });
        assert.equal(res.status, 200);
        const demoted = await res.json();
        assert.equal(demoted.adminRole, "");
        assert.equal(demoted.isSuperAdmin, false);
        assert.equal(roleOf(targetPlain)?.admin_role, "");
      });

      await t.test("system-settings 部分更新不清空三欄", async () => {
        const putSettings = (body: unknown) =>
          adminSettings.PUT(request("/api/admin/system-settings", superSession.token, body));
        let res = await putSettings({
          publicRegistration: false,
          allowedRegistrationEmails: ["allowed@example.test"],
          adminIpAllowlist: ["203.0.113.10"],
          stockAutoUpdateEnabled: true,
        });
        assert.equal(res.status, 200);
        // 只送 stockAutoUpdateEnabled：其餘三欄不變。
        res = await putSettings({ stockAutoUpdateEnabled: false });
        assert.equal(res.status, 200);
        const body = await res.json();
        assert.equal(body.publicRegistration, false);
        assert.deepEqual(body.allowedRegistrationEmails, ["allowed@example.test"]);
        assert.ok(body.adminIpAllowlist.includes("203.0.113.10"));
        assert.equal(body.stockAutoUpdateEnabled, false);
        // 錯誤型別與空 body 回 400 且不寫入。
        for (const bad of [
          { publicRegistration: "yes" },
          { allowedRegistrationEmails: [123] },
          { adminIpAllowlist: 42 },
          { stockAutoUpdateEnabled: "false" },
          {},
          { unknownField: 1 },
        ]) {
          assert.equal((await putSettings(bad)).status, 400, JSON.stringify(bad));
        }
        const row = queryOne(
          "SELECT public_registration, allowed_registration_emails, admin_ip_allowlist FROM system_settings WHERE id = 1",
        );
        assert.equal(row?.public_registration, 0);
        assert.equal(row?.allowed_registration_emails, "allowed@example.test");
        assert.ok(String(row?.admin_ip_allowlist).includes("203.0.113.10"));
      });

      await t.test("legacy report-schedule 部分更新不誤停用他人", async () => {
        const now = Date.now();
        db.run(
          "UPDATE system_settings SET report_schedule_freq = 'daily', report_schedule_hour = 9, report_schedule_weekday = 1, report_schedule_day_of_month = 1, report_schedule_user_ids = ? WHERE id = 1",
          [JSON.stringify([targetPlain, otherUser])],
        );
        for (const uid of [targetPlain, otherUser]) {
          db.run(
            "INSERT INTO report_schedules (id, user_id, freq, hour, weekday, day_of_month, enabled, notify_email, last_run, last_summary, created_at, updated_at) VALUES (?, ?, 'daily', 9, 1, 1, 1, 1, 0, '', ?, ?)",
            [prefix + "-rs-" + uid, uid, now, now],
          );
        }
        const putLegacy = (body: unknown) =>
          legacyBatch.PUT(request("/api/admin/report-schedule", superSession.token, body));
        const enabledOf = (uid: string) =>
          queryOne(
            "SELECT enabled FROM report_schedules WHERE user_id = ? AND freq = 'daily'",
            [uid],
          )?.enabled;
        // 只送 hour：freq／userIds 不變，未列出者不被停用。
        let res = await putLegacy({ hour: 10 });
        assert.equal(res.status, 200);
        const body = await res.json();
        assert.equal(body.freq, "daily");
        assert.equal(body.hour, 10);
        assert.deepEqual(body.userIds, [targetPlain, otherUser]);
        assert.equal(enabledOf(targetPlain), 1);
        assert.equal(enabledOf(otherUser), 1);
        // 非法值回 400，不 clamp、不改現值。
        for (const bad of [{ freq: "hourly" }, { hour: 24 }, { hour: 1.5 }, {}]) {
          assert.equal((await putLegacy(bad)).status, 400, JSON.stringify(bad));
        }
        assert.equal(
          queryOne("SELECT report_schedule_hour FROM system_settings WHERE id = 1")
            ?.report_schedule_hour,
          10,
        );
        // 明確提供 userIds 才同步：未列出者被停用。
        res = await putLegacy({ userIds: [targetPlain] });
        assert.equal(res.status, 200);
        assert.equal(enabledOf(targetPlain), 1);
        assert.equal(enabledOf(otherUser), 0);
      });
    } finally {
      for (const id of allIds) {
        db.run("DELETE FROM report_schedules WHERE user_id = ?", [id]);
        db.run("DELETE FROM login_sessions WHERE user_id = ?", [id]);
        db.run("DELETE FROM data_operation_audit_log WHERE user_id = ?", [id]);
        db.run("DELETE FROM ledger_members WHERE user_id = ?", [id]);
        db.run("DELETE FROM financial_ledgers WHERE id = ?", ["personal:" + id]);
        db.run("DELETE FROM users WHERE id = ?", [id]);
      }
      const columns = Object.keys(configBefore).filter((key) => key !== "id");
      db.run(
        `UPDATE system_settings SET ${columns.map((key) => key + " = ?").join(", ")} WHERE id = 1`,
        columns.map((key) => configBefore[key]),
      );
      db.close();
    }
  });
}
