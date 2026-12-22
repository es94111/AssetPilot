import assert from "node:assert/strict";
import { test } from "node:test";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import {
  auditRetentionCutoff,
  parseAuditRetention,
  purgeExpiredAuditLogs,
} from "../../lib/auditRetention";
import {
  deleteOriginCertTarget,
  resolveOriginCertDeleteTarget,
} from "../../lib/originCertDelete";

const DAY = 86400 * 1000;
const NOW = Date.parse("2026-12-11T00:00:00.000Z");

// --- 保留政策解析與 cutoff（自動 prune 共用同一 helper） ---

test("parseAuditRetention：合法值、預設與無效值", () => {
  assert.deepEqual(parseAuditRetention("30"), { ok: true, value: "30", retentionDays: 30 });
  assert.deepEqual(parseAuditRetention("forever"), { ok: true, value: "forever", retentionDays: null });
  assert.deepEqual(parseAuditRetention(null), { ok: true, value: "90", retentionDays: 90 });
  assert.deepEqual(parseAuditRetention(""), { ok: true, value: "90", retentionDays: 90 });
  assert.equal(parseAuditRetention("7").ok, false);
  assert.equal(parseAuditRetention("garbage").ok, false);
  assert.equal(parseAuditRetention(0).ok, false);
});

test("auditRetentionCutoff：forever 不刪、365 天精確 cutoff、無效值不刪", () => {
  assert.equal(auditRetentionCutoff("forever", NOW), null);
  assert.equal(auditRetentionCutoff("365", NOW), new Date(NOW - 365 * DAY).toISOString());
  assert.equal(auditRetentionCutoff("90", NOW), new Date(NOW - 90 * DAY).toISOString());
  assert.equal(auditRetentionCutoff("invalid", NOW), undefined);
});

// --- purgeExpiredAuditLogs（假 DB 模擬 timestamp < cutoff 語意） ---

function fakeAuditDb(rows: Array<{ id: string; timestamp: string }>) {
  let modified = 0;
  return {
    rows,
    run(sql: string, params?: Array<string | number | null>) {
      assert.match(sql, /DELETE FROM data_operation_audit_log WHERE timestamp < \?/);
      const cutoff = String(params?.[0]);
      const before = rows.length;
      for (let i = rows.length - 1; i >= 0; i--) {
        if (rows[i].timestamp < cutoff) rows.splice(i, 1);
      }
      modified = before - rows.length;
    },
    getRowsModified: () => modified,
  };
}

const isoDaysAgo = (days: number) => new Date(NOW - days * DAY).toISOString();

test("purge retention=90：只刪 91 天前，保留 89 天與剛寫入紀錄", () => {
  const db = fakeAuditDb([
    { id: "old", timestamp: isoDaysAgo(91) },
    { id: "edge-in", timestamp: isoDaysAgo(89) },
    { id: "fresh", timestamp: new Date(NOW).toISOString() },
  ]);
  const result = purgeExpiredAuditLogs(db, "90", NOW);
  assert.equal(result.deleted, 1);
  assert.equal(result.retentionDays, "90");
  assert.equal(result.cutoff, isoDaysAgo(90));
  assert.deepEqual(db.rows.map((r) => r.id), ["edge-in", "fresh"]);
});

test("purge retention=30 邊界：恰 30 天前不刪、30 天又 1 毫秒前刪除", () => {
  const db = fakeAuditDb([
    { id: "exact", timestamp: new Date(NOW - 30 * DAY).toISOString() },
    { id: "just-over", timestamp: new Date(NOW - 30 * DAY - 1).toISOString() },
  ]);
  const result = purgeExpiredAuditLogs(db, "30", NOW);
  assert.equal(result.deleted, 1);
  assert.deepEqual(db.rows.map((r) => r.id), ["exact"]);
});

test("purge forever：deleted=0 且不執行刪除", () => {
  const db = fakeAuditDb([{ id: "ancient", timestamp: isoDaysAgo(3650) }]);
  const result = purgeExpiredAuditLogs(db, "forever", NOW);
  assert.deepEqual(result, { deleted: 0, retentionDays: "forever", cutoff: null });
  assert.equal(db.rows.length, 1);
});

test("purge 無效保留設定：拋錯且不刪任何紀錄", () => {
  const db = fakeAuditDb([{ id: "ancient", timestamp: isoDaysAgo(3650) }]);
  assert.throws(() => purgeExpiredAuditLogs(db, "7", NOW));
  assert.equal(db.rows.length, 1);
});

// --- Origin 憑證／私鑰刪除範圍 ---

test("resolveOriginCertDeleteTarget：預設 cert、key 需 confirm、其他值拒絕", () => {
  assert.deepEqual(resolveOriginCertDeleteTarget(null, null), { ok: true, target: "cert" });
  assert.deepEqual(resolveOriginCertDeleteTarget("cert", null), { ok: true, target: "cert" });
  assert.equal(resolveOriginCertDeleteTarget("key", null).ok, false);
  assert.equal(resolveOriginCertDeleteTarget("key", "wrong").ok, false);
  assert.deepEqual(resolveOriginCertDeleteTarget("key", "DELETE_ORIGIN_KEY"), { ok: true, target: "key" });
  assert.equal(resolveOriginCertDeleteTarget("ca", "DELETE_ORIGIN_KEY").ok, false);
  assert.equal(resolveOriginCertDeleteTarget("all", null).ok, false);
});

test("deleteOriginCertTarget：只刪指定檔案，私鑰與 CA 不受影響", () => {
  const base = fs.mkdtempSync(path.join(os.tmpdir(), "assetpilot-ssl-"));
  try {
    const dir = path.join(base, "Origin Certificates");
    fs.mkdirSync(dir, { recursive: true });
    const cert = path.join(dir, "server.pem");
    const key = path.join(dir, "server.key");
    const ca = path.join(dir, "cloudflare-origin-ca.pem");
    for (const f of [cert, key, ca]) fs.writeFileSync(f, "dummy");

    // 預設刪憑證：key / CA 仍在
    assert.equal(deleteOriginCertTarget(base, "cert"), true);
    assert.equal(fs.existsSync(cert), false);
    assert.equal(fs.existsSync(key), true);
    assert.equal(fs.existsSync(ca), true);

    // 刪私鑰：CA 仍在
    assert.equal(deleteOriginCertTarget(base, "key"), true);
    assert.equal(fs.existsSync(key), false);
    assert.equal(fs.existsSync(ca), true);

    // 檔案不存在不拋錯
    assert.equal(deleteOriginCertTarget(base, "cert"), false);
    assert.equal(fs.existsSync(ca), true);
  } finally {
    fs.rmSync(base, { recursive: true, force: true });
  }
});

// --- PostgreSQL integration（無 DATABASE_URL 時 skip，比照 lineRetirement 模式） ---

if (!process.env.DATABASE_URL) {
  test("admin destructive safety PostgreSQL integration", { skip: "未設定 DATABASE_URL" }, () => {});
} else {
  test("purge / cert delete / login batch-delete 路由層級回歸", async () => {
    const { NextRequest } = await import("next/server");
    const { initDB, getDB, queryOne, queryAll } = await import("../../lib/db");
    const { createLoginSession } = await import("../../lib/sessionHelpers");
    const purgeRoute = await import("../../app/api/admin/data-audit/purge/route");
    const certRoute = await import("../../app/api/admin/certs/origin/route");
    const batchRoute = await import("../../app/api/admin/login-audit/batch-delete/route");
    const { runAuditPruneOnUserRequest } = await import("../../lib/requestMaintenance");

    await initDB();
    const db = getDB();
    const id = "destructive-safety-" + crypto.randomUUID();
    const retentionBefore = queryOne(
      "SELECT audit_log_retention_days FROM system_settings WHERE id = 1",
    )?.audit_log_retention_days;
    const sslBase = fs.mkdtempSync(path.join(os.tmpdir(), "assetpilot-ssl-route-"));
    const prevSslPath = process.env.SSL_PATH;
    process.env.SSL_PATH = sslBase;

    const insertAudit = (rowId: string, timestamp: string) =>
      db.run(
        "INSERT INTO data_operation_audit_log (id, user_id, role, action, ip_address, user_agent, timestamp, result, is_admin_operation, metadata) VALUES (?, ?, 'admin', 'test.seed', '', '', ?, 'success', 1, '{}')",
        [rowId, id, timestamp],
      );
    const auditExists = (rowId: string) =>
      !!queryOne("SELECT id FROM data_operation_audit_log WHERE id = ?", [rowId]);

    try {
      db.run(
        "INSERT INTO users (id, email, password_hash, display_name, is_admin, admin_role) VALUES (?, ?, '', 'Test', 1, 'super')",
        [id, id + "@example.test"],
      );
      const session = createLoginSession(id, 0, {});
      const request = (pathName: string, method: string, body?: unknown) =>
        new NextRequest("http://localhost" + pathName, {
          method,
          headers: {
            cookie: "authToken=" + session.token,
            "content-type": "application/json",
            origin: "http://localhost",
          },
          body: body === undefined ? undefined : JSON.stringify(body),
        });

      // 先觸發一次自動 prune 初始化 24 小時冷卻，避免首個已驗證請求的
      // requestMaintenance 在 purge 路由檢查 confirm 前先刪掉逾期 fixture。
      // 觸發時先設 forever，確保這次 prune 不刪任何資料稽核紀錄。
      db.run("UPDATE system_settings SET audit_log_retention_days = 'forever' WHERE id = 1");
      runAuditPruneOnUserRequest();

      const now = Date.now();
      insertAudit(id + "-old", new Date(now - 91 * DAY).toISOString());
      insertAudit(id + "-recent", new Date(now - 89 * DAY).toISOString());
      db.run("UPDATE system_settings SET audit_log_retention_days = '90' WHERE id = 1");

      // 即使已過冷卻期，交接後的自動清理也不能碰到待處理的紀錄。
      const previousJobs = process.env.ASSETPILOT_GO_JOBS;
      try {
        process.env.ASSETPILOT_GO_JOBS = "audit-prune";
        runAuditPruneOnUserRequest(now + DAY + 1);
        assert.equal(auditExists(id + "-old"), true);
      } finally {
        if (previousJobs === undefined) delete process.env.ASSETPILOT_GO_JOBS;
        else process.env.ASSETPILOT_GO_JOBS = previousJobs;
      }

      // 無 confirm：400 且紀錄不變
      const noConfirm = await purgeRoute.POST(request("/api/admin/data-audit/purge", "POST", {}));
      assert.equal(noConfirm.status, 400);
      assert.equal(auditExists(id + "-old"), true);
      assert.equal(auditExists(id + "-recent"), true);

      // 正確 confirm：只刪逾期，保留期內與 purge 稽核本身留存
      const purged = await purgeRoute.POST(
        request("/api/admin/data-audit/purge", "POST", { confirm: "PURGE_EXPIRED_AUDIT_LOGS" }),
      );
      assert.equal(purged.status, 200);
      const purgedBody = await purged.json();
      assert.equal(purgedBody.retention_days, "90");
      assert.ok(purgedBody.deleted >= 1);
      assert.equal(auditExists(id + "-old"), false);
      assert.equal(auditExists(id + "-recent"), true);
      const purgeAudits = queryAll(
        "SELECT metadata FROM data_operation_audit_log WHERE user_id = ? AND action = 'admin.audit.purge'",
        [id],
      );
      assert.equal(purgeAudits.length, 1);
      const metadata = JSON.parse(String(purgeAudits[0].metadata));
      assert.equal(metadata.retention_days, "90");
      assert.equal(metadata.cutoff, purgedBody.cutoff);
      assert.equal(metadata.deleted_count, purgedBody.deleted);

      // forever：刪 0
      insertAudit(id + "-ancient", new Date(now - 3650 * DAY).toISOString());
      db.run("UPDATE system_settings SET audit_log_retention_days = 'forever' WHERE id = 1");
      const foreverRes = await purgeRoute.POST(
        request("/api/admin/data-audit/purge", "POST", { confirm: "PURGE_EXPIRED_AUDIT_LOGS" }),
      );
      assert.equal(foreverRes.status, 200);
      assert.deepEqual(await foreverRes.json(), {
        ok: true, deleted: 0, retention_days: "forever", cutoff: null,
      });
      assert.equal(auditExists(id + "-ancient"), true);

      // cert DELETE：預設只刪 pem；key 無 confirm 不刪；正確 confirm 只刪 key；CA 永遠保留
      const dir = path.join(sslBase, "Origin Certificates");
      fs.mkdirSync(dir, { recursive: true });
      const cert = path.join(dir, "server.pem");
      const key = path.join(dir, "server.key");
      const ca = path.join(dir, "cloudflare-origin-ca.pem");
      for (const f of [cert, key, ca]) fs.writeFileSync(f, "dummy");

      assert.equal((await certRoute.DELETE(request("/api/admin/certs/origin", "DELETE"))).status, 200);
      assert.equal(fs.existsSync(cert), false);
      assert.equal(fs.existsSync(key), true);
      assert.equal(fs.existsSync(ca), true);

      assert.equal(
        (await certRoute.DELETE(request("/api/admin/certs/origin?target=key", "DELETE"))).status,
        400,
      );
      assert.equal(fs.existsSync(key), true);

      assert.equal(
        (await certRoute.DELETE(request("/api/admin/certs/origin?target=ca&confirm=DELETE_ORIGIN_KEY", "DELETE"))).status,
        400,
      );
      assert.equal(fs.existsSync(ca), true);

      assert.equal(
        (await certRoute.DELETE(request("/api/admin/certs/origin?target=key&confirm=DELETE_ORIGIN_KEY", "DELETE"))).status,
        200,
      );
      assert.equal(fs.existsSync(key), false);
      assert.equal(fs.existsSync(ca), true);

      // login batch-delete：無 confirm 400；超過 500 筆 400
      const batchNoConfirm = await batchRoute.POST(
        request("/api/admin/login-audit/batch-delete", "POST", { ids: ["x"] }),
      );
      assert.equal(batchNoConfirm.status, 400);
      const batchTooMany = await batchRoute.POST(
        request("/api/admin/login-audit/batch-delete", "POST", {
          ids: Array.from({ length: 501 }, (_, i) => "id-" + i),
          confirm: "DELETE_LOGIN_AUDIT_LOGS",
        }),
      );
      assert.equal(batchTooMany.status, 400);
    } finally {
      db.run("DELETE FROM data_operation_audit_log WHERE user_id = ?", [id]);
      db.run("DELETE FROM users WHERE id = ?", [id]);
      db.run("UPDATE system_settings SET audit_log_retention_days = ? WHERE id = 1", [
        String(retentionBefore ?? "90"),
      ]);
      if (prevSslPath === undefined) delete process.env.SSL_PATH;
      else process.env.SSL_PATH = prevSslPath;
      fs.rmSync(sslBase, { recursive: true, force: true });
      // 關閉 PostgreSQL 連線池，否則測試程序不會結束（比照 adminSafeUpdates）。
      db.close();
    }
  });
}
