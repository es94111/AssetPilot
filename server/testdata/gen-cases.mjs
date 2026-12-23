// 執行 cases/<群組>.mjs，用現行 TypeScript 函式產生該群組的標準答案。
// 用法：node gen-cases.mjs <AssetPilot 路徑> <輸出資料夾> [群組 ...]，沒有指定群組就全部執行。
import { execFileSync } from 'node:child_process';
import { readdirSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const caseGroups = () => readdirSync(new URL('./cases/', import.meta.url))
  .filter((name) => name.endsWith('.mjs')).map((name) => name.slice(0, -4)).sort();

// Load the TypeScript import hooks only in a child with synthetic settings.
// Do not inherit deployment secrets or any database URL from the shell.
export function runScript(script, repo, out) {
  execFileSync(
    process.execPath,
    [
      '--experimental-transform-types',
      '--import',
      new URL('./reference-hooks.mjs', import.meta.url).href,
      '--import',
      pathToFileURL(join(repo, 'tests/setup/register.mjs')).href,
      fileURLToPath(new URL(script, import.meta.url)),
      repo,
      out,
    ],
    { stdio: 'inherit', env: { NODE_ENV: 'test', TZ: 'UTC', LANG: 'en_US.UTF-8', NODE_REFERENCE_DIR: repo } },
  );
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [repo, out, ...groups] = process.argv.slice(2);
  if (!repo || !out) throw new Error('Usage: node gen-cases.mjs <repo> <output> [group ...]');
  for (const group of groups.length ? groups : caseGroups()) runScript(`./cases/${group}.mjs`, resolve(repo), resolve(out));
}
