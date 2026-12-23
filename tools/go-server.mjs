// 編譯並啟動 Go 伺服器，給 npm run dev、npm start 與瀏覽器測試共用。
import { spawn, spawnSync } from 'node:child_process';
import { mkdirSync } from 'node:fs';
import path from 'node:path';

export const root = path.resolve(import.meta.dirname, '..');
const exe = process.platform === 'win32' ? '.exe' : '';

/** 執行檔的位置。瀏覽器測試的 testkit 也放在這裡。 */
export const binary = (name) => path.join(root, '.next', 'go', name + exe);

export function build(name) {
  mkdirSync(path.dirname(binary(name)), { recursive: true });
  const { status, error } = spawnSync('go', ['build', '-o', binary(name), `./cmd/${name}`], { cwd: path.join(root, 'server'), stdio: 'inherit' });
  if (error) console.error(`找不到 Go，請先安裝 server/go.mod 指定的版本：${error.message}`);
  if (status !== 0) process.exit(1);
}

/** 啟動 Go。Go 停止時這個程式也跟著結束，收到停止訊號時先讓 Go 把工作做完。 */
export function serve(env) {
  const { LEGACY_URL: _, ...rest } = process.env;
  const server = spawn(binary('assetpilot'), [], { cwd: root, stdio: 'inherit', env: { ...rest, ...env } });
  for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => server.kill(signal));
  server.on('exit', (code) => process.exit(code ?? 1));
  return server;
}
