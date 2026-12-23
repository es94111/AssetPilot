// 完整備份還原的安全性：不可信任的 ZIP 不能耗盡資源，也不能讓資料指向別人的。
// 案例和 server/internal/userdata 的 TestBundleLimits、TestReferencesToOthers 對應。
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import JSZip from "jszip";
import { BUNDLE_LIMITS, BundleError, openBundle, readJson } from "../../lib/bundleArchive.ts";

const MANIFEST = '{"format":"assetpilot-user-bundle","version":1}';
const MB = 1024 * 1024;

async function makeZip(files: Record<string, string | Buffer>): Promise<Buffer> {
  const zip = new JSZip();
  zip.file("manifest.json", MANIFEST);
  for (const [name, body] of Object.entries(files)) zip.file(name, body);
  return zip.generateAsync({ type: "nodebuffer", compression: "DEFLATE" });
}

const accounts = "data/accounts.json";
const list = (item: string, times: number) => `[${Array(times).fill(item).join(",")}]`;

test("很小的上傳不能解開成大量內容，拒絕時說明原因", async (t) => {
  const uniqueNames = `[${Array.from({ length: 50_000 }, (_, i) => `{"k${i}":0}`).join(",")}]`;
  for (const [name, files, message] of [
    ["列數太多", { [accounts]: list("{}", 50_001) }, `${accounts} 超過 50000 列，無法還原`],
    ["不是物件的項目也算", { [accounts]: list("0", 2_000_000) }, `${accounts} 超過 50000 列，無法還原`],
    ["交易可以比較多列", { "data/transactions.json": list("{}", 100_001) }, "data/transactions.json 超過 100000 列，無法還原"],
    ["一列很長", { [accounts]: `[{"id":"${"x".repeat(2 * MB)}"}]` }, `${accounts} 有一列超過 1 MB，無法還原`],
    ["一列有很多欄位", { [accounts]: `[{${'"a":0,'.repeat(400_000)}"id":1}]` }, `${accounts} 有一列超過 1 MB，無法還原`],
    ["整份是一個大物件", { [accounts]: `{${'"a":[],'.repeat(400_000)}"b":0}` }, `${accounts} 超過 50000 列，無法還原`],
    ["巢狀太深", { [accounts]: `[{"id":${"[".repeat(17)}${"]".repeat(17)}}]` }, `${accounts} 的巢狀超過 16 層，無法還原`],
    ["欄位名稱都不同", { [accounts]: uniqueNames }, `${accounts} 有超過 200 種欄位名稱，無法還原`],
    ["單一資料表太大", { [accounts]: " ".repeat(65 * MB) }, `${accounts} 解開後太大，無法還原`],
    ["資料總量太大", { "data/a.json": " ".repeat(65 * MB), "data/b.json": " ".repeat(65 * MB) }, "備份檔裡的資料解開後太大，無法還原"],
    ["單張照片太大", { "attachments/x": Buffer.alloc(51 * MB) }, "備份檔裡的照片有一個超過 50 MB，無法還原"],
    ["格式錯誤", { [accounts]: '[{"id":' }, `${accounts} 格式錯誤，備份檔可能已損毀`],
  ] as Array<[string, Record<string, string | Buffer>, string]>) {
    await t.test(name, async () => {
      const zip = await makeZip(files);
      const started = Date.now();
      await assert.rejects(
        async () => {
          const opened = await openBundle(zip);
          for (const file of Object.keys(files)) readJson(opened, file);
        },
        (error) => error instanceof BundleError && error.message === message,
      );
      assert.ok(Date.now() - started < 10_000, "拒絕花了太久");
    });
  }

  await t.test("剛好在上限內的可以讀取", async () => {
    const opened = await openBundle(
      await makeZip({ [accounts]: list("{}", 50_000), "data/user_settings.json": `[{"a":${"[".repeat(16)}${"]".repeat(16)}}]` }),
    );
    assert.equal((readJson(opened, accounts) as unknown[]).length, 50_000);
    assert.ok(readJson(opened, "data/user_settings.json"));
  });

  await t.test("檔案太多，標頭寫的數量是假的", async () => {
    const entry = Buffer.alloc(46);
    entry.write("PK\x01\x02", "latin1");
    const end = Buffer.alloc(22);
    end.write("PK\x05\x06", "latin1");
    const zip = Buffer.concat([...Array<Buffer>(BUNDLE_LIMITS.files + 1).fill(entry), end]);
    await assert.rejects(openBundle(zip), { message: "備份檔裡的檔案超過 20000 個，無法還原" });
  });

  // 宣告的大小可以造假。實際解開的量以宣告的大小為硬上限，多出來就視為損毀。
  for (const [name, declared] of [["宣告得比實際小", 10], ["宣告得比實際大", 40 * MB]] as const) {
    await t.test(name, async () => {
      const zip = await makeZip({ [accounts]: " ".repeat(30 * MB) });
      let changed = 0;
      for (let at = zip.indexOf("PK\x01\x02"); at >= 0; at = zip.indexOf("PK\x01\x02", at + 4)) {
        if (zip.readUInt32LE(at + 24) !== 30 * MB) continue;
        zip.writeUInt32LE(declared, at + 24);
        changed += 1;
      }
      assert.equal(changed, 1);
      await assert.rejects(openBundle(zip), { message: "無法讀取 ZIP 檔，請確認上傳的是未損毀的備份檔" });
    });
  }

  await t.test("內容損毀", async () => {
    const zip = new JSZip();
    zip.file(accounts, '[{"id":"original"}]');
    const body = await zip.generateAsync({ type: "nodebuffer" });
    body[body.indexOf("original")] ^= 1;
    await assert.rejects(openBundle(body), { message: "無法讀取 ZIP 檔，請確認上傳的是未損毀的備份檔" });
  });
});

test("對照表和 Go 版完全相同", async () => {
  const { BUNDLE_REFERENCES, BUNDLE_OTHER_IDS, BUNDLE_RESTORE_ORDER } = await import("../../lib/bundleReferences.ts");
  const names: Record<string, string> = {
    invoicesTable: "expense_invoices", invoiceItemsTable: "expense_invoice_items", tagsTable: "transaction_tags",
    tagLinksTable: "transaction_tag_links", attachmentsTable: "transaction_attachments",
  };
  const go = fs.readFileSync("server/internal/userdata/references.go", "utf8")
    .replace(/\b(invoicesTable|invoiceItemsTable|tagsTable|tagLinksTable|attachmentsTable)\b/g, (name) => `"${names[name]}"`);
  const kinds = { clearNull: "null", clearEmpty: "empty", required: "required", keepDeleted: "keepDeleted" };
  const section = go.slice(go.indexOf("var references = "), go.indexOf("// otherIDs"));
  const parsed: Record<string, string[][]> = {};
  let table = "";
  for (const [, key, column, target, kind] of section.matchAll(/^\t"(\w+)":|\{"(\w+)", "(\w+)", (\w+)\}/gm)) {
    if (key) parsed[(table = key)] = [];
    else parsed[table].push([column, target, kinds[kind as keyof typeof kinds]]);
  }
  assert.ok(Object.keys(parsed).length > 10);
  assert.deepEqual(BUNDLE_REFERENCES, parsed);
  const order = go.slice(go.indexOf("var restoreOrder"), go.indexOf("// check 核對"));
  assert.deepEqual(BUNDLE_RESTORE_ORDER, [...order.matchAll(/"(\w+)"/g)].map((m) => m[1]));
  const others = go.slice(go.indexOf("var otherIDs"), go.indexOf("// restoreOrder"));
  assert.deepEqual(Object.keys(BUNDLE_OTHER_IDS).sort(), [...others.matchAll(/"(\w+)" \+ "(\.\w+)"/g)].map((m) => m[1] + m[2]).sort());
});

// 查名稱的 SQL 分散在很多檔案，MCP 工具、信件與推播不容易逐一執行，所以直接檢查原始碼。
test("查名稱的 JOIN 都有核對擁有者", () => {
  const missing: string[] = [];
  let joins = 0;
  for (const root of ["lib", "app/api"]) {
    for (const file of fs.readdirSync(root, { recursive: true, encoding: "utf8" })) {
      if (!file.endsWith(".ts")) continue;
      fs.readFileSync(path.join(root, file), "utf8").split("\n").forEach((line, i) => {
        const join = /\bJOIN (?:accounts|categories|stocks|transaction_tags|recurring) (\w+) ON (.*)/.exec(line);
        if (!join) return;
        joins += 1;
        if (!join[2].includes(`${join[1]}.user_id`)) missing.push(`${root}/${file}:${i + 1}`);
      });
    }
  }
  assert.ok(joins > 40, `只找到 ${joins} 處`);
  assert.deepEqual(missing, []);
});

test("還原與讀取都不能碰到別人的資料", { skip: !process.env.DATABASE_URL }, async (t) => {
  const photos = fs.mkdtempSync(path.join(os.tmpdir(), "assetpilot-bundle-"));
  process.env.TRANSACTION_PHOTO_LOCAL_DIR = photos;
  // 登入後順便執行的自動工作會抓股價。測試不連外網。
  process.env.ASSETPILOT_GO_JOBS = "audit-prune,reports,stock-price,push,recurring,stock-recurring,webhook";
  t.mock.method(globalThis, "fetch", async () => {
    throw new Error("測試不可連外網");
  });
  const { NextRequest } = await import("next/server");
  const { initDB, getDB, queryAll, queryOne } = await import("../../lib/db.ts");
  const { createLoginSession } = await import("../../lib/sessionHelpers.ts");
  const { exportUserBundle, restoreUserBundle } = await import("../../lib/userDataBundle.ts");
  const { BUNDLE_REFERENCES, BUNDLE_OTHER_IDS, BUNDLE_RESTORE_ORDER } = await import("../../lib/bundleReferences.ts");
  const bundleRoute = await import("../../app/api/account/data-bundle/route.ts");
  await initDB();
  const db = getDB();
  t.after(() => {
    fs.rmSync(photos, { recursive: true, force: true });
    db.close();
  });
  const run = crypto.randomUUID().slice(0, 8);
  const [jia, yi, other] = ["jia", "yi", "other"].map((name) => `${name}-${run}`);
  const mine = (id: string) => `${id}-${run}`; // 測試庫可能重複使用，識別碼每次都不同
  for (const id of [jia, yi, other])
    db.run("INSERT INTO users (id, email, password_hash, display_name, is_admin) VALUES (?, ?, '', 'x', 0)", [id, id + "@example.test"]);
  const cookie = `authToken=${createLoginSession(jia, 0, {}).token}`;
  const secret = `乙的名稱${run}`;
  db.run("INSERT INTO categories (id, user_id, name, type) VALUES (?, ?, ?, 'expense')", [mine("yc"), yi, secret]);
  db.run("INSERT INTO accounts (id, user_id, name) VALUES (?, ?, ?)", [mine("ya"), yi, secret]);
  db.run("INSERT INTO stocks (id, user_id, symbol, name) VALUES (?, ?, ?, ?)", [mine("ys"), yi, secret, secret]);
  db.run("INSERT INTO transactions (id, user_id, type, amount, currency, date) VALUES (?, ?, 'expense', 1, 'TWD', '2026-01-01')", [mine("yt"), yi]);
  db.run("INSERT INTO transaction_tags (id, user_id, name, name_key, created_at, updated_at) VALUES (?, ?, ?, 'x', 1, 1)", [mine("yg"), yi, secret]);
  db.run("INSERT INTO stock_dividends (id, user_id, stock_id, date) VALUES (?, ?, ?, '2026-01-01')", [mine("yd"), yi, mine("ys")]);
  db.run("INSERT INTO stock_recurring (id, user_id, stock_id, frequency) VALUES (?, ?, ?, 'monthly')", [mine("yq"), yi, mine("ys")]);
  db.run("INSERT INTO recurring (id, user_id, type, amount, frequency) VALUES (?, ?, 'expense', 1, 'monthly')", [mine("yp"), yi]);
  const tables = [...BUNDLE_RESTORE_ORDER.filter((name) => !name.startsWith("invoice_")), "transaction_attachments"];
  const snapshot = (owner: string) =>
    tables.flatMap((name) => queryAll(`SELECT to_jsonb(x)::text AS line FROM ${name} x WHERE user_id = ? ORDER BY 1`, [owner]).map((row) => `${name} ${row.line}`));
  const id = (text: string) => text.replace(/#(\w+)/g, (_, name) => mine(name));
  const restore = async (files: Record<string, string>, owner = jia) =>
    restoreUserBundle(owner, await makeZip(Object.fromEntries(Object.entries(files).map(([name, body]) => [`data/${name}.json`, id(body)]))));
  const one = (sql: string) => String(queryOne(id(sql))?.v).replaceAll(`-${run}`, "");

  await t.test("每個 *_id 欄位都決定了怎麼核對", () => {
    const known = [...Object.entries(BUNDLE_REFERENCES).flatMap(([name, refs]) => refs.map(([column]) => `${name}.${column}`)), ...Object.keys(BUNDLE_OTHER_IDS)];
    const columns = queryAll("SELECT table_name || '.' || column_name AS v FROM information_schema.columns WHERE table_schema = current_schema() AND column_name LIKE '%\\_id' AND column_name <> 'user_id'")
      .map((row) => String(row.v)).filter((name) => tables.includes(name.split(".")[0]));
    assert.ok(columns.length > 20);
    assert.deepEqual(columns.filter((name) => !known.includes(name)), []);
  });

  await t.test("指向別人的欄位清空，不能清空的略過整列", async () => {
    const before = snapshot(yi);
    const result = await restore({
      categories: '[{"id":"#c1","name":"x","type":"expense","parent_id":"#yc"},{"id":"#c2","name":"子","type":"expense","parent_id":"#c3"},{"id":"#c3","name":"父","type":"expense","parent_id":""}]',
      accounts: '[{"id":"#a1","name":"x","linked_bank_id":"#ya"},{"id":"#a2","name":"卡","linked_bank_id":"#a3"},{"id":"#a3","name":"銀行"}]',
      credit_card_repayment_summaries: `[{"id":"#r1","date":"2026-01-01","from_account_id":"#ya","from_account_name":"x","from_currency":"TWD","total_amount":1,"created_at":1,"updated_at":1},
        {"id":"#r2","date":"2026-01-01","from_account_id":"gone","from_account_name":"已刪除","from_currency":"TWD","total_amount":1,"created_at":1,"updated_at":1}]`,
      recurring: '[{"id":"#p1","type":"expense","amount":1,"frequency":"monthly","category_id":"#yc","account_id":"#ya"},{"id":"#p2","type":"expense","amount":1,"frequency":"monthly","category_id":"gone","account_id":"gone-too"}]',
      transactions: `[
        {"id":"#t1","type":"expense","amount":1,"date":"2026-01-01","category_id":"#yc","account_id":"#ya","transfer_to_account_id":"#ya","linked_id":"#yt","source_recurring_id":"#yp","repayment_summary_id":"#r1"},
        {"id":"#t2","type":"transfer_out","amount":1,"date":"2026-01-01","category_id":"#c1","account_id":"#a1","transfer_to_account_id":"#a2","linked_id":"#t3","source_recurring_id":"#p2","repayment_summary_id":"#r2"},
        {"id":"#t3","type":"transfer_in","amount":1,"date":"2026-01-01","account_id":"#a2","linked_id":"#t2","CATEGORY_ID":"#yc","unknown":[[1]],"note) VALUES ('1'); --":1},
        {"id":"#yt","type":"income","amount":999,"date":"2026-01-01"}]`,
      expense_invoices: '[{"id":"#i1","invoice_number":"AB1","issue_date":"2026-01-01","issued_at":"","period":"","seller_name":"","seller_id":"","invoice_total":5,"allocation_method":"manual","TRANSACTION_ID":"#yt","bound_amount":1}]',
      transaction_tags: '[{"id":"#g1","name":"x","created_at":1,"updated_at":1}]',
      transaction_tag_links: '[{"transaction_id":"#t1","tag_id":"#yg","created_at":1},{"transaction_id":"#yt","tag_id":"#g1","created_at":1},{"transaction_id":"#t1","tag_id":"#g1","created_at":1}]',
      budgets: '[{"id":"#b1","amount":1,"category_id":"#yc"},{"id":"#b2","amount":1,"category_id":null},{"id":"#b3","amount":1,"category_id":"#c1"}]',
      stocks: '[{"id":"#s1","symbol":"1","name":"x","account_id":"#ya"}]',
      stock_dividends: '[{"id":"#d1","stock_id":"#ys","date":"2026-01-01"},{"id":"#d2","stock_id":"#s1","date":"2026-01-01","account_id":"#ya"},{"id":"#d3","date":"2026-01-01"}]',
      stock_recurring: '[{"id":"#q1","stock_id":"#ys","frequency":"monthly"},{"id":"#q2","stock_id":"#s1","frequency":"monthly","account_id":"gone"},{"id":"#q3","stock_id":"#s1","frequency":"monthly","account_id":"#ya"}]',
      stock_transactions: `[{"id":"#k1","stock_id":"#ys","type":"buy","shares":1,"price":1,"date":"2026-01-01"},
        {"id":"#k2","stock_id":"#s1","type":"buy","shares":1,"price":1,"date":"2026-01-01","account_id":"#ya","linked_dividend_id":"#yd","recurring_plan_id":"#yq"},
        {"id":"#k3","stock_id":"#s1","type":"buy","shares":1,"price":1,"date":"2026-01-01","account_id":"#a1","linked_dividend_id":"#d2","recurring_plan_id":"#q2"}]`,
      transaction_attachments: '[{"id":"0123456789abcdef0123456789abcdef","transaction_id":"#yt"},{"id":"11111111111111111111111111111111","transaction_id":"../../../x"}]',
    });
    assert.deepEqual(snapshot(yi), before);
    assert.deepEqual(snapshot(jia).filter((line) => new RegExp(`"y[a-z]-${run}"`).test(line)), []);
    const mineOnly = `WHERE user_id = '${jia}'`;
    for (const [sql, want] of [
      [`SELECT string_agg(id || '=' || parent_id, ' ' ORDER BY id) v FROM categories ${mineOnly}`, "c1= c2=c3 c3="],
      [`SELECT string_agg(id || '=' || linked_bank_id, ' ' ORDER BY id) v FROM accounts ${mineOnly}`, "a1= a2=a3 a3="],
      [`SELECT string_agg(id || '=' || from_account_id, ' ' ORDER BY id) v FROM credit_card_repayment_summaries ${mineOnly}`, "r2=gone"],
      [`SELECT string_agg(id || COALESCE(category_id, '-') || COALESCE(account_id, '-'), ' ') v FROM recurring ${mineOnly}`, "p2gonegone-too"],
      [`SELECT string_agg(concat_ws(',', id, COALESCE(category_id, '-'), COALESCE(account_id, '-'), transfer_to_account_id, linked_id, source_recurring_id, repayment_summary_id), ' ' ORDER BY id) v FROM transactions ${mineOnly}`,
        "t1,-,-,,,, t2,c1,a1,a2,t3,p2,r2 t3,-,a2,,t2,,"],
      [`SELECT id || COALESCE(transaction_id, '-') v FROM expense_invoices ${mineOnly}`, "i1-"],
      [`SELECT string_agg(transaction_id || tag_id, ' ') v FROM transaction_tag_links ${mineOnly}`, "t1g1"],
      [`SELECT string_agg(id || COALESCE(category_id, '-'), ' ' ORDER BY id) v FROM budgets ${mineOnly}`, "b2- b3c1"],
      [`SELECT string_agg(id || account_id, ' ') v FROM stocks ${mineOnly}`, "s1"],
      [`SELECT string_agg(id || account_id, ' ') v FROM stock_dividends ${mineOnly}`, "d2"],
      [`SELECT string_agg(id || account_id, ' ') v FROM stock_recurring ${mineOnly}`, "q2gone"],
      [`SELECT string_agg(concat_ws(',', id, account_id, linked_dividend_id, recurring_plan_id), ' ' ORDER BY id) v FROM stock_transactions ${mineOnly}`, "k2,,, k3,a1,d2,q2"],
      [`SELECT count(*) v FROM transaction_attachments ${mineOnly}`, "0"],
    ]) assert.equal(one(sql), want, sql);
    const skipped = Object.fromEntries(Object.entries(result.perTable).filter(([, v]) => v.skipped).map(([name, v]) => [name, v.skipped]));
    assert.deepEqual(skipped, {
      credit_card_repayment_summaries: 1, transactions: 1, transaction_tag_links: 2, budgets: 1,
      recurring: 1, stock_dividends: 2, stock_recurring: 2, stock_transactions: 1, transaction_attachments: 2,
    });
  });

  await t.test("既有的資料不更動", async () => {
    db.run("INSERT INTO transactions (id, user_id, type, amount, date, linked_id) VALUES (?, ?, 'expense', 1, '2026-01-01', 'gone')", [mine("old"), other]);
    const result = await restore({ transactions: '[{"id":"#old","type":"expense","amount":2,"date":"2026-01-01","linked_id":""},{"id":"#new","type":"expense","amount":2,"date":"2026-01-01","linked_id":"gone"},{"id":"#new","type":"expense","amount":3,"date":"2026-01-01"}]' }, other);
    assert.deepEqual(result.perTable.transactions, { inserted: 1, skipped: 2 });
    assert.equal(one(`SELECT string_agg(id || amount || linked_id, ' ' ORDER BY id) v FROM transactions WHERE user_id = '${other}'`), "new2 old1gone");
  });

  await t.test("中途失敗時整份取消", async () => {
    const before = snapshot(other);
    await assert.rejects(restore({ categories: '[{"id":"#z1","name":"x","type":"expense"}]', accounts: '[{"name":"沒有識別碼"}]' }, other));
    await assert.rejects(restore({ categories: '[{"id":"#z1","name":"x","type":"expense"}]', user_settings: "[" }, other), BundleError);
    assert.deepEqual(snapshot(other), before);
  });

  await t.test("資料庫裡已經指向別人的資料，讀取時看不到名稱", async () => {
    const month = new Date().toISOString().slice(0, 7);
    db.run("INSERT INTO transactions (id, user_id, type, amount, twd_amount, currency, date, category_id, account_id, transfer_to_account_id, created_at) VALUES (?, ?, 'expense', 9999, 9999, 'TWD', ?, ?, ?, ?, 9)",
      [mine("bad"), jia, `${month}-01`, mine("yc"), mine("ya"), mine("ya")]);
    db.run("INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) VALUES (?, ?, ?, 1)", [mine("bad"), mine("yg"), jia]);
    db.run("INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) VALUES (?, ?, ?, 'buy', 1, 1, '2026-01-01')", [mine("bad"), jia, mine("ys")]);
    db.run("INSERT INTO stock_dividends (id, user_id, stock_id, date) VALUES (?, ?, ?, '2026-01-01')", [mine("bad"), jia, mine("ys")]);
    db.run("INSERT INTO stock_recurring (id, user_id, stock_id, frequency) VALUES (?, ?, ?, 'monthly')", [mine("bad"), jia, mine("ys")]);
    for (const route of ["dashboard", "transactions", "transactions/export", "stock-transactions", "stock-dividends", "stock-recurring"]) {
      const { GET } = await import(`../../app/api/${route}/route.ts`);
      const response = await GET(new NextRequest(`http://localhost/api/${route}`, { headers: { cookie } }));
      const body = await response.text();
      assert.equal(response.status, 200, `${route} ${body}`);
      assert.ok(!body.includes(secret), `${route} 看得到別人的名稱`);
    }
  });

  await t.test("正常的備份可以來回還原，包含照片與舊版欄位", async () => {
    const photo = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==", "base64");
    const photoId = crypto.randomUUID().replaceAll("-", "");
    const txId = crypto.randomUUID().replaceAll("-", "");
    const zip = await makeZip({
      "data/transactions.json": JSON.stringify([
        { id: txId, user_id: "別台機器的人", type: "expense", amount: 12.5, date: "2026-02-28", note: '🌕 引號" \n', old_column: "舊版欄位" },
      ]),
      "data/transaction_attachments.json": JSON.stringify([{ id: photoId, user_id: "x", transaction_id: txId, storage: "s3", filename: "a.png", mime_type: "image/png", created_at: 42 }]),
      [`attachments/${photoId}`]: photo,
    });
    const post = () =>
      bundleRoute.POST(new NextRequest("http://localhost/api/account/data-bundle", { method: "POST", body: new Uint8Array(zip), headers: { cookie, origin: "http://localhost" } }));
    const [first, second] = await Promise.all([post(), post()]); // 同時送出時排隊，第二份全部略過
    const answers = [await first.json(), await second.json()];
    assert.deepEqual(answers.map((a) => a.attachmentsRestored).sort(), [0, 1], JSON.stringify(answers));
    const { buffer } = await exportUserBundle(jia);
    const opened = await openBundle(buffer);
    const row = (readJson(opened, "data/transactions.json") as Array<Record<string, unknown>>).find((r) => r.id === txId)!;
    assert.deepEqual([row.user_id, row.amount, row.note], [jia, 12.5, '🌕 引號" \n']);
    assert.deepEqual(await opened.file(`attachments/${photoId}`)!.async("nodebuffer"), photo);
    const again = await restoreUserBundle(jia, buffer);
    assert.equal(Object.values(again.perTable).reduce((n, v) => n + v.inserted, 0), 0);
  });

  await t.test("總列數有上限", async () => {
    const limit = BUNDLE_LIMITS.totalRows;
    BUNDLE_LIMITS.totalRows = 3;
    try {
      await assert.rejects(restore({ categories: "[{},{}]", accounts: "[{},{}]" }), { message: "備份檔的資料超過 3 列，無法還原" });
    } finally {
      BUNDLE_LIMITS.totalRows = limit;
    }
  });
});
