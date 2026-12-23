// 瀏覽器測試的伺服器：編譯 Go，送出 web-dist 的靜態網頁。由 playwright.config.ts 啟動。
import { spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, rmSync } from 'node:fs';
import path from 'node:path';
import { e2eDir, serverBinary, testkitBinary } from './e2e-paths.mjs';

const root = path.resolve(import.meta.dirname, '..');
const web = path.join(root, 'web-dist');
if (!existsSync(path.join(web, 'index.html'))) throw new Error('找不到 web-dist，請先執行 npm run build');

rmSync(e2eDir, { recursive: true, force: true });
mkdirSync(e2eDir, { recursive: true });
for (const [output, name] of [[serverBinary, 'assetpilot'], [testkitBinary, 'testkit']]) {
  const { status } = spawnSync('go', ['build', '-o', output, `./cmd/${name}`], { cwd: path.join(root, 'server'), stdio: 'inherit' });
  if (status !== 0) process.exit(1);
}

const env = {
  ...process.env,
  WEB_DIR: web,
  // 不讀也不寫專案的 .env。
  ENV_PATH: path.join(e2eDir, '.env'),
  HOSTNAME: '127.0.0.1',
  NODE_ENV: 'production',
};
delete env.LEGACY_URL;
const server = spawn(serverBinary, [], { cwd: root, stdio: 'inherit', env });
for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => server.kill(signal));
server.on('exit', (code) => process.exit(code ?? 1));
