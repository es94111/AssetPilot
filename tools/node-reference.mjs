// 準備 Node 參考版本，給 server/ 的對照測試使用：
//
//   node tools/node-reference.mjs            取得程式並安裝套件
//   node tools/node-reference.mjs --build    另外建置 Next.js，雙站比對需要
//
// 參考版本是 node-reference 標記指向的提交，也就是最後一個含 Node 伺服器的版本，之後不再更新。
// 放在 .node-reference，或 NODE_REFERENCE_DIR 指定的資料夾。做過的步驟不會重做。
// 要用 Node 24 執行：參考版本的測試需要 --experimental-transform-types，Node 26 已經移除。
// --ref <提交> 只在標記建立以前使用。資料夾是別處取出的程式（例如 CI 的 checkout）時只安裝套件。
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { defaultReference, marker, repository } from '../server/testdata/reference.mjs';

const { values } = parseArgs({ options: { build: { type: 'boolean' }, ref: { type: 'string', default: 'node-reference' } } });
const dir = path.resolve(process.env.NODE_REFERENCE_DIR || defaultReference);

function fail(message) {
  console.error(`[node-reference] ${message}`);
  process.exit(1);
}
if (!process.version.startsWith('v24.')) fail(`參考版本要用 Node 24，現在是 ${process.version}`);

function git(cwd, ...args) {
  const { status, stdout, stderr } = spawnSync('git', ['-C', cwd, ...args], { encoding: 'utf8' });
  return { ok: status === 0, out: (stdout ?? '').trim(), error: (stderr ?? '').trim() };
}
function run(command, args, env = {}) {
  // Windows 的 npm 是 .cmd，要經過 shell 才能執行；參數都是固定文字。
  // nosemgrep: javascript.lang.security.audit.spawn-shell-true.spawn-shell-true
  const { status } = spawnSync(command, args, {
    cwd: dir, stdio: 'inherit', shell: process.platform === 'win32', env: { ...process.env, NEXT_TELEMETRY_DISABLED: '1', ...env },
  });
  if (status !== 0) fail(`${command} ${args.join(' ')} 失敗`);
}

const wanted = git(repository, 'rev-parse', '--verify', '--quiet', `${values.ref}^{commit}`);
if (!existsSync(path.join(dir, '.git'))) {
  if (!wanted.ok) fail(`找不到 ${values.ref}，請先執行 git fetch origin tag node-reference`);
  if (existsSync(dir) && readdirSync(dir).length > 0) fail(`${dir} 裡面有別的檔案，不覆蓋`);
  const added = git(repository, 'worktree', 'add', '--detach', dir, wanted.out);
  if (!added.ok) fail(`git worktree 失敗：${added.error}`);
} else if (wanted.ok && git(dir, 'rev-parse', 'HEAD').out !== wanted.out) {
  const moved = git(dir, 'checkout', '--detach', wanted.out); // 有改過的檔案時 git 會拒絕，不會蓋掉
  if (!moved.ok) fail(`${dir} 不是 ${values.ref}，也換不過去：${moved.error}`);
}
const commit = git(dir, 'rev-parse', 'HEAD').out;
if (!existsSync(path.join(dir, 'lib', 'pgSyncWorker.cjs'))) fail(`${commit} 沒有 Node 伺服器，不能當參考版本`);
// 對照用的程式改過就不可信。未追蹤的檔案（例如建置產物）不影響。
const dirty = git(dir, 'status', '--porcelain', '--untracked-files=no').out;
if (dirty) fail(`${dir} 的檔案被改過，請還原後再試：\n${dirty}`);

const lock = createHash('sha256').update(readFileSync(path.join(dir, 'package-lock.json'))).digest('hex');
const state = `${commit}\n${lock}\n`;
const installed = path.join(dir, marker);
const current = existsSync(installed) ? readFileSync(installed, 'utf8') : '';
if (current.split('\n')[1] !== lock) run('npm', ['ci', '--no-audit', '--no-fund']);
if (current !== state) writeFileSync(installed, state);

const built = path.join(dir, 'build', '.assetpilot-reference');
if (values.build && !(existsSync(built) && readFileSync(built, 'utf8') === state)) {
  const home = mkdtempSync(path.join(tmpdir(), 'node-reference-')); // 建置時不能讀到或產生真的 .env
  try {
    run('npm', ['run', 'build'], { ENV_PATH: path.join(home, '.env') });
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
  mkdirSync(path.dirname(built), { recursive: true });
  writeFileSync(built, state);
}
console.log(`[node-reference] ${dir}：${commit.slice(0, 8)}${values.build ? '，已建置' : ''}`);
