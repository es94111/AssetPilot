// tests/lib/recurringRules.test.ts — 修改固定收支之後的入帳日期。案例與 Go 的 internal/recurring 共用。
// 需要 DATABASE_URL，沒有設定時略過。
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test, { after } from "node:test";

interface RuleCase {
  name: string;
  today?: string; // 沒填是 2026-12-23
  frequency: string;
  start: string;
  last?: string; // 已經存的 last_generated
  paused?: boolean; // 開始前是暫停的，先恢復再入帳
  posted?: string[]; // 已經入帳的期數。沒有 last 時是舊規則清空了進度
  edit?: { frequency?: string; start: string; today?: string }; // 入帳一次之後修改，到了 today 再入帳一次
  edits?: { frequency?: string; start: string; today?: string }[]; // 依序修改好幾次，每次之後都入帳一次
  want: string[]; // 最後全部的入帳日
}

const cases: RuleCase[] = JSON.parse(
  readFileSync(new URL("../../server/testdata/rules/recurring.json", import.meta.url), "utf8"),
);

if (!process.env.DATABASE_URL) {
  test("修改固定收支之後的入帳日期（略過：未設定 DATABASE_URL）", () => {});
} else {
  const { NextRequest } = await import("next/server");
  const { initDB, getDB, queryAll } = await import("../../lib/db.ts");
  const { initializeKeyring } = await import("../../lib/keyring.ts");
  const { createLoginSession } = await import("../../lib/sessionHelpers.ts");
  const { processRecurringForUser } = await import("../../lib/recurringHelpers.ts");
  const { __setNowMs } = await import("../../lib/userTime.ts");
  const { PUT } = await import("../../app/api/recurring/[id]/route.ts");
  const { PATCH } = await import("../../app/api/recurring/[id]/toggle/route.ts");
  await initDB();
  initializeKeyring();
  const db = getDB();
  after(() => {
    __setNowMs(null);
    db.close();
  });

  cases.forEach((c, i) => {
    test(c.name, async () => {
      const id = `recur${process.pid}-${i}`;
      const post = (today: string) => {
        __setNowMs(Date.parse(`${today}T04:00:00Z`));
        processRecurringForUser(id, { userTimezone: "Asia/Taipei" });
      };
      let today = c.today ?? "2026-12-23";
      try {
        db.run("INSERT INTO users (id, email, password_hash, display_name, timezone, created_at) VALUES (?, ?, 'disabled', ?, 'Asia/Taipei', '2026-01-01T00:00:00Z')", [id, `${id}@example.test`, id]);
        db.run("INSERT INTO recurring (id, user_id, type, amount, frequency, start_date, last_generated) VALUES (?, ?, 'expense', 70, ?, ?, ?)", [id, id, c.frequency, c.start, c.last ?? null]);
        for (const day of c.posted ?? []) {
          db.run("INSERT INTO transactions (id, user_id, type, amount, date, source_recurring_id, scheduled_date, created_at) VALUES (?, ?, 'expense', 70, ?, ?, ?, 0)", [`${id}-${day}`, id, day, id, day]);
        }
        if (c.paused) {
          __setNowMs(Date.parse(`${today}T04:00:00Z`));
          db.run("UPDATE recurring SET is_active = 0 WHERE id = ?", [id]);
          const origin = "http://localhost";
          const response = await PATCH(
            new NextRequest(`${origin}/api/recurring/${id}/toggle`, {
              method: "PATCH", headers: { Cookie: `authToken=${createLoginSession(id, 0, {}).token}`, Origin: origin },
            }),
            { params: Promise.resolve({ id }) },
          );
          assert.deepEqual(await response.json(), { isActive: true });
        }
        post(today);
        for (const edit of c.edits ?? (c.edit ? [c.edit] : [])) {
          const { token } = createLoginSession(id, 0, {});
          const origin = "http://localhost";
          const response = await PUT(
            new NextRequest(`${origin}/api/recurring/${id}`, {
              method: "PUT",
              headers: { Cookie: `authToken=${token}`, Origin: origin, "Content-Type": "application/json" },
              body: JSON.stringify({ frequency: edit.frequency ?? c.frequency, startDate: edit.start, amount: 70, note: "改過" }),
            }),
            { params: Promise.resolve({ id }) },
          );
          assert.equal(response.status, 200, await response.clone().text());
          post((today = edit.today ?? today));
        }
        post(today); // 再執行一次也不會多
        assert.deepEqual(
          queryAll("SELECT scheduled_date FROM transactions WHERE user_id = ? ORDER BY scheduled_date, id", [id]).map((row) => row.scheduled_date),
          c.want,
        );
      } finally {
        for (const table of ["transactions", "recurring"]) db.run(`DELETE FROM ${table} WHERE user_id = ?`, [id]);
        db.run("DELETE FROM users WHERE id = ?", [id]);
      }
    });
  });
}
