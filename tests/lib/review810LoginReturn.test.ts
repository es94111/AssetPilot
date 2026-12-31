import test from "node:test";
import assert from "node:assert/strict";
import { safeOAuthReturnTo } from "../../lib/loginReturn.ts";

// 8.1.0 審查：伺服器真的會產生的 returnTo 都要保留。
test("8.1.0：合法的登入返回網址不受收緊影響", () => {
  const back = (path: string) => safeOAuthReturnTo(new URLSearchParams(`returnTo=${encodeURIComponent(path)}`).get("returnTo"));
  const state = new URLSearchParams({ state: "狀態 + 1/=\n\u007f|\\..//", redirect_uri: "https://chatgpt.com/connector/oauth/x?a=1#b", scope: "mcp:read", resource: "https://asset.example/api/mcp" });
  for (const path of [
    `/oauth/authorize?${state}`,
    "/oauth/authorize?client_id=https%3A%2F%2Fchatgpt.com%2Foauth%2Fclient.json&redirect_uri=http%3A%2F%2F127.0.0.1%3A33418%2Fcallback",
    "/settings/ledgers", `/settings/ledgers?invite=${"a".repeat(64)}`, "/settings/ledgers?invited=1", "/settings/ledgers?invited=1&openExternalBrowser=1", "/settings/account?open=security", "/settings/admin?tab=users", "/settings/export",
  ]) assert.equal(back(path), path);
});

test("8.1.0：繞過寫法一律不接受", () => {
  for (const path of [
    "/\\evil.test/settings/ledgers", "/\t/evil.test", "/settings/%6cedgers", "/./settings/ledgers", "/settings/ledgers/", "/settings/ledgers/..", "/%2e%2e/settings/ledgers",
    "/settings/ledgers;x", " /settings/ledgers", "/settings/ledgers\u0000", "javascript:alert(1)", "\\\\evil.test", "/@evil.test", "/settings/account/../ledgers",
  ]) assert.equal(safeOAuthReturnTo(path), "", JSON.stringify(path));
});
