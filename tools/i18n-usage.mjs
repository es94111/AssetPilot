#!/usr/bin/env node
// 文字檔裡每一條是誰在用：只有網頁、只有 App，或兩邊都用。
//
//   node tools/i18n-usage.mjs --write   重新標記，並刪掉沒有人用的
//   node tools/i18n-usage.mjs --check   CI 用：標記和程式對不上，或有沒人用的，就失敗
//
// 標記寫在 ARB 的 "x-only"：web 不會放進 App，app 不會放進網頁，沒有標記的兩邊都放。
// 網頁第一次打開要下載整份文字，App 也要整份打包，所以各自只帶自己的。
//
// 認得的寫法：完整的鍵、`ui.tx.${type}` 這種前半固定的範本，以及 'ui.tx' 這種之後才接上後半的前綴。
// 前綴底下的全部算有用到，寧可多留，不會誤刪。
import fs from 'node:fs';
import path from 'node:path';

const ROOT = path.resolve(import.meta.dirname, '..');
const ARB = path.join(ROOT, 'shared', 'i18n', 'app_zh_Hant_TW.arb');
const SKIP = new Set(['node_modules', 'generated', 'dictionaries', 'build', '.dart_tool', 'web-dist']);

function* files(folder, wanted) {
  const at = path.join(ROOT, folder);
  if (!fs.existsSync(at)) return;
  for (const entry of fs.readdirSync(at, { withFileTypes: true })) {
    if (SKIP.has(entry.name)) continue;
    const name = path.join(folder, entry.name);
    if (entry.isDirectory()) yield* files(name, wanted);
    else if (wanted.test(entry.name)) yield fs.readFileSync(path.join(ROOT, name), 'utf8');
  }
}

/** 網頁用點分開的路徑，App 用連在一起的鍵。 */
function collect(folders, wanted, token) {
  const words = new Set(), prefixes = new Set();
  for (const folder of folders) for (const text of files(folder, wanted)) {
    for (const [, word] of text.matchAll(token.word)) words.add(word);
    for (const [, prefix] of text.matchAll(token.prefix)) prefixes.add(prefix);
  }
  return { words, prefixes: [...prefixes] };
}

const web = collect(['app', 'components', 'hooks', 'lib', 'tests'], /\.(ts|tsx|mts)$/, {
  word: /['"`]([A-Za-z][\w-]*(?:\.[\w-]+)+)['"`]/g, prefix: /`([A-Za-z][\w-]*\.[\w.-]*)\$\{/g,
});
const app = collect(['mobile/lib', 'mobile/test', 'mobile/integration_test'], /\.dart$/, {
  word: /['"]([a-z]\w+)['"]/g, prefix: /['"]([a-z]\w{5,})\$\{?/g,
});

const arb = JSON.parse(fs.readFileSync(ARB, 'utf8'));
const keys = Object.keys(arb).filter((key) => !key.startsWith('@'));
const pathOf = (key) => arb[`@${key}`]?.['x-webPath'] ?? '';
const onWeb = (key) => {
  const at = pathOf(key), parts = at.split('.');
  return web.words.has(at) || web.prefixes.some((prefix) => at.startsWith(prefix))
    || parts.some((_, i) => i >= 2 && web.words.has(parts.slice(0, i).join('.')));
};
const onApp = (key) => app.words.has(key) || app.prefixes.some((prefix) => key.startsWith(prefix));

const unused = [], wrong = [];
for (const key of keys) {
  const byWeb = onWeb(key), byApp = onApp(key), meta = arb[`@${key}`];
  if (!byWeb && !byApp) { unused.push(key); continue; }
  const only = byWeb && byApp ? undefined : byWeb ? 'web' : 'app';
  if (meta['x-only'] !== only) wrong.push([key, only]);
}

if (process.argv.includes('--write')) {
  for (const key of unused) { delete arb[key]; delete arb[`@${key}`]; }
  for (const [key, only] of wrong) {
    if (only) arb[`@${key}`]['x-only'] = only;
    else delete arb[`@${key}`]['x-only'];
  }
  const eol = fs.readFileSync(ARB, 'utf8').includes('\r\n') ? '\r\n' : '\n';
  fs.writeFileSync(ARB, `${JSON.stringify(arb, null, 2)}\n`.replaceAll('\n', eol));
  console.log(`刪掉沒人用的 ${unused.length} 條，更新標記 ${wrong.length} 條`);
} else if (unused.length || wrong.length) {
  if (unused.length) console.error(`沒有人用的文字：\n  ${unused.slice(0, 30).join('\n  ')}${unused.length > 30 ? `\n  …共 ${unused.length} 條` : ''}`);
  if (wrong.length) console.error(`標記和程式對不上：\n  ${wrong.slice(0, 30).map(([key, only]) => `${key} 應為 ${only ?? '兩邊都用'}`).join('\n  ')}${wrong.length > 30 ? `\n  …共 ${wrong.length} 條` : ''}`);
  console.error('請執行 node tools/i18n-usage.mjs --write，再重新產生三端的文字檔。');
  process.exit(1);
} else {
  const count = (only) => keys.filter((key) => arb[`@${key}`]['x-only'] === only).length;
  console.log(`文字 ${keys.length} 條都有人用：只有網頁 ${count('web')}、只有 App ${count('app')}、兩邊 ${count(undefined)}`);
}
