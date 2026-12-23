// 瀏覽器測試的另一種執行方式：Go 直接送出靜態網頁，完全沒有 Node 伺服器。
//
//   npm run build:web -- --out .next/web-dist
//   node tools/e2e-static.mjs [playwright 的參數]
//
// 設定 E2E_IMAGE 時改為測試容器映像，不需要先建置網頁，也不需要 TEST_DATABASE_URL：
//
//   E2E_IMAGE=<映像> node tools/e2e-static.mjs
//
// 需要 TEST_DATABASE_URL，會在裡面另外建立一個資料庫，用完刪除。只能在 Linux 執行：
// 測試放在獨立的網路空間，連不到外網，也不受其他測試影響。
import { spawn, spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, mkdtempSync, openSync, readFileSync, rmSync } from 'node:fs';
import net from 'node:net';
import { homedir, tmpdir } from 'node:os';
import path from 'node:path';

const PORT = 3100;
const DB = 'postgres://assetpilot:assetpilot@127.0.0.1:5432/';

function relay(listen, target) {
  return new Promise((resolve) => {
    const server = net.createServer((client) => {
      const other = net.connect(target);
      client.pipe(other).pipe(client);
      client.on('error', () => other.destroy());
      other.on('error', () => client.destroy());
    });
    server.listen(listen, () => resolve(server));
  });
}
const finished = (child) => new Promise((resolve) => { child.on('exit', (code) => resolve(code ?? 1)); });

async function inside(run, args) {
  const ip = (...a) => spawnSync('ip', a, { stdio: 'inherit' });
  ip('link', 'set', 'lo', 'up');
  // 瀏覽器要看到 lo 以外的介面才認為有連線。這個介面沒有接到任何地方。
  ip('link', 'add', 'v0', 'type', 'veth', 'peer', 'name', 'v1');
  ip('addr', 'add', '10.9.9.1/24', 'dev', 'v0');
  ip('link', 'set', 'v0', 'up');
  ip('link', 'set', 'v1', 'up');
  ip('route', 'add', 'default', 'via', '10.9.9.2', 'dev', 'v0');
  await relay({ host: '127.0.0.1', port: 5432 }, { path: path.join(run, 'pg') });

  const log = openSync(path.join(run, 'go.log'), 'a');
  let go;
  if (process.env.E2E_IMAGE) await relay({ host: '127.0.0.1', port: PORT }, { path: path.join(run, 'web') });
  else go = spawn(path.join(run, 'assetpilot'), [], {
    stdio: ['ignore', log, log], env: { ...process.env, PORT: String(PORT), HOSTNAME: '127.0.0.1', NODE_ENV: 'production' },
  });
  for (let i = 0; ; i += 1) {
    // nosemgrep: typescript.react.security.react-insecure-request.react-insecure-request -- 只連本機的測試伺服器
    const ready = await fetch(`http://127.0.0.1:${PORT}/api/health`).then((r) => r.ok, () => false);
    if (ready) break;
    if ((go && go.exitCode !== null) || i > 150) throw new Error('Go 沒有啟動');
    await new Promise((r) => setTimeout(r, 200));
  }
  const code = await finished(spawn('npx', ['playwright', 'test', '--config=playwright.static.config.ts', '--retries=0', '--reporter=line', ...args], {
    stdio: 'inherit', env: { ...process.env, CI: 'true', PORT: '3000', E2E_BASE_URL: `http://localhost:${PORT}` },
  }));
  if (go) {
    go.kill('SIGTERM');
    await finished(go);
  }
  process.exit(code);
}

// 映像用建議的安全設定執行，接在不能對外連線的網路。
const POSTGRES = 'postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73';
function containers(image, env) {
  const id = `assetpilot-e2e-${randomBytes(4).toString('hex')}`;
  const [db, app] = [`${id}-db`, `${id}-app`];
  const docker = (...args) => {
    const r = spawnSync('docker', args, { encoding: 'utf8', maxBuffer: 256 << 20 });
    if (r.status !== 0) throw new Error(`docker ${args[0]}：${r.stderr}`);
    return `${r.stdout}${args[0] === 'logs' ? r.stderr : ''}`.trim();
  };
  const address = (name) => docker('inspect', '--format', '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}', name);
  const stop = () => {
    spawnSync('docker', ['rm', '--force', '--volumes', db, app]);
    spawnSync('docker', ['network', 'rm', id]);
  };
  try {
    docker('network', 'create', '--internal', id);
    docker('run', '--detach', '--name', db, '--network', id, '--network-alias', 'postgres', '--tmpfs', '/var/lib/postgresql/data',
      '--env', 'POSTGRES_DB=assetpilot_e2e', '--env', 'POSTGRES_USER=assetpilot', '--env', 'POSTGRES_PASSWORD=assetpilot', POSTGRES);
    docker('run', '--detach', '--name', app, '--network', id, '--read-only', '--cap-drop', 'ALL', '--security-opt', 'no-new-privileges',
      '--volume', '/tmp', '--volume', '/app/data', '--volume', '/app/uploads', '--env', 'DATABASE_URL=postgres://assetpilot:assetpilot@postgres:5432/assetpilot_e2e',
      '--env', `JWT_SECRET=${env.JWT_SECRET}`, '--env', `API_TOKEN_ENCRYPTION_KEY=${env.API_TOKEN_ENCRYPTION_KEY}`,
      '--env', `ALLOWED_ORIGINS=${env.ALLOWED_ORIGINS}`, image);
    return { pg: address(db), web: address(app), logs: () => docker('logs', app), stop };
  } catch (error) {
    stop();
    throw error;
  }
}

// isolate 在獨立的網路空間執行 inside，回傳結束代碼。
async function isolate(run, args, env) {
  const isolated = ['unshare', '--map-root-user', '--net', '--pid', '--fork', '--kill-child', '--mount-proc',
    process.execPath, import.meta.filename, '--inside', run, ...args];
  // 同一台電腦最多同時跑兩份瀏覽器測試，和其他工作共用這兩把鎖。
  const locks = [1, 2].map((i) => path.join(homedir(), 'locks', `e2e-${i}`)).filter((file) => existsSync(file));
  if (locks.length === 0) return finished(spawn(isolated[0], isolated.slice(1), { stdio: 'inherit', env }));
  for (;;) {
    for (const lock of locks) {
      const code = await finished(spawn('flock', ['-n', '-E', '99', lock, ...isolated], { stdio: 'inherit', env }));
      if (code !== 99) return code;
    }
    await new Promise((r) => setTimeout(r, 1000));
  }
}

function report(log) {
  const errors = log.split('\n').filter((line) => line.includes('"level":"ERROR"'));
  console.log(`Go 伺服器紀錄：${errors.length} 筆錯誤`);
  for (const line of errors.slice(0, 5)) console.log(line);
}

const SECRETS = {
  JWT_SECRET: 'e2e-ci-jwt-secret-not-for-production-use-0123456789', API_TOKEN_ENCRYPTION_KEY: '0'.repeat(64),
  ALLOWED_ORIGINS: `http://localhost:${PORT}`, // 檢查 Passkey 的簽章需要知道網站的來源
};

async function outsideImage(image, args) {
  const run = mkdtempSync(path.join(tmpdir(), 'e2e-static-'));
  const site = containers(image, SECRETS);
  const bridges = [];
  let code = 1;
  try {
    bridges.push(await relay(path.join(run, 'pg'), { host: site.pg, port: 5432 }), await relay(path.join(run, 'web'), { host: site.web, port: 3000 }));
    code = await isolate(run, args, { ...process.env, ...SECRETS, DATABASE_URL: `${DB}assetpilot_e2e` });
    report(site.logs());
  } finally {
    for (const bridge of bridges) bridge.close();
    site.stop();
    rmSync(run, { recursive: true, force: true });
  }
  process.exit(code);
}

async function outside(args) {
  const web = path.resolve(process.env.WEB_DIR || '.next/web-dist');
  if (!existsSync(path.join(web, 'index.html'))) throw new Error('找不到網頁，請先執行 npm run build:web -- --out .next/web-dist');
  const run = mkdtempSync(path.join(tmpdir(), 'e2e-static-'));
  const { default: pg } = await import('pg');
  const base = new URL(process.env.TEST_DATABASE_URL);
  const admin = new pg.Client({ connectionString: base.href });
  await admin.connect();
  const name = `e2e_${randomBytes(5).toString('hex')}_test`;
  let bridge, code = 1;
  try {
    if (spawnSync('go', ['build', '-o', path.join(run, 'assetpilot'), './cmd/assetpilot'], { cwd: 'server', stdio: 'inherit' }).status !== 0) throw new Error('Go 編譯失敗');
    await admin.query(`CREATE DATABASE ${name}`);
    bridge = await relay(path.join(run, 'pg'), { host: base.hostname, port: Number(base.port || 5432) });
    const env = {
      ...process.env, ...SECRETS, WEB_DIR: web, DATABASE_URL: DB + name, ENV_PATH: path.join(run, '.env'),
    };
    delete env.LEGACY_URL;
    code = await isolate(run, args, env);
    report(readFileSync(path.join(run, 'go.log'), 'utf8'));
  } finally {
    bridge?.close();
    await admin.query(`DROP DATABASE IF EXISTS ${name} WITH (FORCE)`);
    await admin.end();
    rmSync(run, { recursive: true, force: true });
  }
  process.exit(code);
}

const [flag, run, ...rest] = process.argv.slice(2);
if (flag === '--inside') await inside(run, rest);
else if (process.env.E2E_IMAGE) await outsideImage(process.env.E2E_IMAGE, process.argv.slice(2));
else await outside(process.argv.slice(2));
