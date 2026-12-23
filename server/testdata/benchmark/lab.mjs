// Node 與 Go 的比較量測共用的測試環境，由 compare.mjs、soak-go.mjs、explain.mjs 使用，在 Linux 執行。
//
//   量測程式（主機）──HTTP──▶ Node 站或 Go 站（容器）──▶ PostgreSQL 17（容器）
//                                      └──▶ 外部服務替身 stub.mjs（容器）
//
// 容器網路不能對外連線，外部服務的網址一律由替身回應。所有東西的名稱都以 ap49- 開頭，down() 只清除這些。
import assert from 'node:assert/strict';
import { execFile, execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import pg from 'pg';

export const root = fileURLToPath(new URL('../../../', import.meta.url));
export const state = join(homedir(), 'bench-ap49'); // 不放在副本裡，ap 同步檔案時才不會被刪掉
const here = join(root, 'server/testdata/benchmark');
const postgres = 'postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73';
const nodeImage = 'node:24-trixie-slim@sha256:fc3d17e5f2086c620cceb5410af6a7b1e44e6e3079865fbd991101784c896fe6';
const s3Image = 'versity/versitygw@sha256:6c597c8e9f7aa4ea25ebc1c414349949d1b385a08eac84705e1ec2a876bb8158';
export const goImage = 'ap49-go:bench'; // docker build -f Dockerfile.go，見 README
const network = 'ap49-net';
export const origin = 'http://localhost:3000';
export const s3 = {
  host: 's3.eu-central-1.s4.mega.io', region: 'eu-central-1', bucket: 'restic-bucket',
  key: 'AKBENCH0000000000', secret: 'bench-secret-for-isolated-network', password: 'bench-restic-passphrase',
};
const outside = ['query1.finance.yahoo.com', 'mis.twse.com.tw', 'openapi.twse.com.tw', 'www.twse.com.tw', 'www.tpex.org.tw',
  'updates.push.services.mozilla.com', 'api.resend.com', 'ipinfo.io', 'raw.githubusercontent.com', 'hooks.example.com', s3.host];

const run = promisify(execFile);
export const docker = (...args) => execFileSync('docker', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
const quiet = (...args) => { try { return docker(...args); } catch { return ''; } };
const ip = (name) => docker('inspect', '-f', `{{(index .NetworkSettings.Networks "${network}").IPAddress}}`, name);

export function saved() { return JSON.parse(readFileSync(join(state, 'state.json'), 'utf8')); }
export function save(fields) {
  const file = join(state, 'state.json');
  writeFileSync(file, JSON.stringify({ ...(existsSync(file) ? saved() : {}), ...fields }));
}

// admin 是主機到資料庫的連線，只用來建立副本、查統計，不參與量測。
export async function admin(database = 'postgres') {
  const { password } = saved();
  const port = /:(\d+)$/.exec(docker('port', 'ap49-pg', '5432/tcp').split('\n')[0])[1];
  const client = new pg.Client({ host: '127.0.0.1', port, user: 'postgres', password, database });
  await client.connect();
  return client;
}
export const databaseURL = (name, host) => `postgresql://postgres:${saved().password}@${host}/${name}`;

export async function copyDatabase(name, template) {
  const client = await admin();
  try {
    await client.query(`DROP DATABASE IF EXISTS ${name} WITH (FORCE)`);
    await client.query(`CREATE DATABASE ${name} TEMPLATE ${template}`);
  } finally { await client.end(); }
}

function certificates() {
  const dir = join(state, 'certs');
  mkdirSync(dir, { recursive: true });
  const openssl = (...args) => execFileSync('openssl', args, { cwd: dir, stdio: 'ignore' });
  openssl('req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '3', '-keyout', 'ca.key', '-out', 'ca.pem', '-subj', '/CN=AssetPilot benchmark CA');
  openssl('req', '-newkey', 'rsa:2048', '-nodes', '-keyout', 'server.key', '-out', 'server.csr', '-subj', '/CN=stub');
  writeFileSync(join(dir, 'san'), 'subjectAltName=' + outside.map((h) => 'DNS:' + h).join(','));
  openssl('x509', '-req', '-in', 'server.csr', '-CA', 'ca.pem', '-CAkey', 'ca.key', '-CAcreateserial', '-days', '3', '-out', 'server.pem', '-extfile', 'san');
}

export async function up() {
  mkdirSync(state, { recursive: true });
  // 程式不允許 Webhook 與推播連到內部或保留的位址，所以用一段看起來是公開的位址。網路是 --internal，
  // 連不出去，這段位址在網際網路上也沒有對外公告。
  for (let i = 0; !quiet('network', 'inspect', network); i++) {
    assert.ok(i < 16, '無法建立網路');
    quiet('network', 'create', '--internal', '--subnet', `30.49.113.${(15 - i) * 16}/28`, network);
  }
  if (quiet('inspect', '-f', '{{.State.Running}}', 'ap49-pg') !== 'true') {
    save({ password: randomBytes(24).toString('hex') });
    docker('run', '-d', '--name', 'ap49-pg', '-p', '127.0.0.1::5432', '--shm-size', '256m', '-e', 'POSTGRES_PASSWORD=' + saved().password,
      '-e', 'POSTGRES_DB=assetpilot_bench_test', postgres, '-c', 'shared_preload_libraries=pg_stat_statements');
    docker('network', 'connect', '--alias', 'postgres', network, 'ap49-pg');
    for (let i = 0; ; i++) {
      try { docker('exec', 'ap49-pg', 'pg_isready', '-h', '127.0.0.1', '-U', 'postgres'); break; } catch { assert.ok(i < 60); await delay(500); }
    }
  }
  if (quiet('inspect', '-f', '{{.State.Running}}', 'ap49-stub') !== 'true') {
    certificates();
    docker('run', '-d', '--name', 'ap49-s3', '--network', network, '--network-alias', 's3store', '-e', 'ROOT_ACCESS_KEY=' + s3.key,
      '-e', 'ROOT_SECRET_KEY=' + s3.secret, '--tmpfs', '/data', s3Image, '--region', s3.region, 'posix', '/data');
    docker('exec', 'ap49-s3', 'mkdir', '/data/' + s3.bucket);
    cpSync(join(here, 'stub.mjs'), join(state, 'stub.mjs'));
    docker('run', '-d', '--name', 'ap49-stub', '--network', network, ...outside.flatMap((h) => ['--network-alias', h]),
      '-v', join(state, 'certs') + ':/certs:ro', '-v', join(state, 'stub.mjs') + ':/stub.mjs:ro', nodeImage, 'node', '/stub.mjs');
  }
}

export function down() {
  for (const name of docker('ps', '-a', '--format', '{{.Names}}').split('\n').filter((n) => n.startsWith('ap49-'))) quiet('rm', '-f', '-v', name);
  quiet('network', 'rm', network);
  rmSync(state, { recursive: true, force: true });
}

export const stubCounts = async () => (await fetch(`http://${ip('ap49-stub')}:8080/`)).json();

// buildGo 編譯和正式映像相同的程式，另外多開一個量測用的埠，見 overlay/instrument.go.txt。
export function buildGo() {
  const overlay = join(state, 'overlay.json');
  writeFileSync(overlay, JSON.stringify({ Replace: {
    [join(root, 'server/cmd/assetpilot/station_off.go')]: join(here, 'overlay/instrument.go.txt'),
  } }));
  execFileSync('go', ['build', '-trimpath', '-buildvcs=false', '-ldflags=-s -w', '-overlay', overlay, '-o', join(state, 'assetpilot'), './cmd/assetpilot'],
    { cwd: join(root, 'server'), stdio: 'inherit', env: { ...process.env, CGO_ENABLED: '0', GOFLAGS: '-p=6' } });
}

export class Station {
  constructor(kind) { this.kind = kind; this.name = 'ap49-' + kind; }

  // start 回傳從程序開始到能回應、以及到能登入使用的毫秒數。
  async start(database, { token, memory, extra = [] } = {}) {
    quiet('rm', '-f', '-v', this.name);
    this.data = mkdtempSync(join(state, this.kind + '-'));
    cpSync(saved().envFile, join(this.data, '.env'));
    mkdirSync(join(this.data, 'uploads'));
    this.temp = mkdtempSync(join(state, this.kind + '-tmp-')); // 不能放在資料目錄裡，Restic 備份會把整個目錄複製過去
    const env = {
      DATABASE_URL: databaseURL(database, 'postgres:5432'), ENV_PATH: '/data/.env', HOME: '/data', TMPDIR: '/tmp', NODE_ENV: 'production',
      PORT: '3000', HOSTNAME: '0.0.0.0', ALLOWED_ORIGINS: origin, NEXT_TELEMETRY_DISABLED: '1',
      NODE_EXTRA_CA_CERTS: '/certs/ca.pem', SSL_CERT_FILE: '/certs/ca.pem', ASSETPILOT_RESTIC_DATA_DIR: '/data',
      EMAIL_PROVIDER_PRIMARY: 'resend', RESEND_API_KEY: 'bench', RESEND_FROM_EMAIL: 'bench@example.test', BENCH_METRICS: '0.0.0.0:6060',
    };
    const args = ['run', '-d', '--name', this.name, '--network', network, '--user', '1000:1000', '-v', this.data + ':/data', '-v', this.temp + ':/tmp',
      '-v', join(state, 'certs') + ':/certs:ro', ...(memory ? ['--memory', memory, '--memory-swap', memory] : []),
      ...Object.entries(env).flatMap(([k, v]) => ['-e', k + '=' + v]), ...extra];
    if (this.kind !== 'node') { // old 是修改前的版本，見 compare.mjs 的 --pair
      args.push('-v', join(state, this.kind === 'old' ? 'assetpilot-old' : 'assetpilot') + ':/usr/local/bin/assetpilot:ro', '-v', join(this.data, 'uploads') + ':/app/uploads', goImage);
    } else {
      args.push('-v', root + ':/app', '-w', '/app', nodeImage, 'node', 'node_modules/next/dist/bin/next', 'start', '--hostname', '0.0.0.0', '--port', '3000');
    }
    docker(...args);
    const from = this.attach();
    const until = async (path, headers) => {
      for (;;) {
        try {
          const res = await fetch(this.base + path, { headers, signal: AbortSignal.timeout(10000) });
          await res.arrayBuffer();
          if (res.status === 200) return Date.now() - from;
        } catch { /* 還在啟動 */ }
        if (Date.now() - from > 90000) throw new Error(this.name + ' 沒有啟動：' + this.logs());
        await delay(10);
      }
    };
    const healthMs = await until('/api/health', {});
    const usableMs = token ? await until('/api/auth/me', { Cookie: 'authToken=' + token, 'X-Forwarded-For': '10.9.0.1' }) : undefined;
    return { healthMs, usableMs };
  }

  // attach 連到已經在執行的站台，回傳程序開始的時間。
  attach() {
    this.ip = ip(this.name);
    this.base = `http://${this.ip}:3000`;
    const [pid, started] = docker('inspect', '-f', '{{.State.Pid}} {{.State.StartedAt}}', this.name).split(' ');
    this.pid = Number(pid);
    this.data ??= docker('inspect', '-f', '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Source}}{{end}}{{end}}', this.name);
    this.temp ??= docker('inspect', '-f', '{{range .Mounts}}{{if eq .Destination "/tmp"}}{{.Source}}{{end}}{{end}}', this.name);
    return Date.parse(started);
  }

  logs() { try { return execFileSync('sh', ['-c', `docker logs --tail 60 ${this.name} 2>&1`], { encoding: 'utf8' }); } catch { return ''; } }

  // memory 讀取站台主程序的實體用量（RSS，KiB）。anon 不含可以隨時丟掉的檔案快取。
  memory() {
    const text = readFileSync(`/proc/${this.pid}/status`, 'utf8');
    // nosemgrep: javascript.lang.security.audit.detect-non-literal-regexp.detect-non-literal-regexp -- name 是下面寫死的欄位名稱，不是外部輸入
  const field = (name) => Number(new RegExp(`^${name}:\\s+(\\d+)`, 'm').exec(text)[1]);
    return { rssKiB: field('VmRSS'), anonKiB: field('RssAnon'), threads: field('Threads') };
  }

  // group 是整個容器的用量，包含 restic 等子程序。
  group() {
    const path = readFileSync(`/proc/${this.pid}/cgroup`, 'utf8').trim().split('::')[1];
    const dir = '/sys/fs/cgroup' + path;
    const stat = Object.fromEntries(readFileSync(dir + '/memory.stat', 'utf8').trim().split('\n').map((l) => l.split(' ')));
    const events = Object.fromEntries(readFileSync(dir + '/memory.events', 'utf8').trim().split('\n').map((l) => l.split(' ')));
    return { anonKiB: Math.round(stat.anon / 1024), currentKiB: Math.round(readFileSync(dir + '/memory.current', 'utf8') / 1024),
      peakKiB: Math.round(readFileSync(dir + '/memory.peak', 'utf8') / 1024), oomKills: Number(events.oom_kill) };
  }

  async runtime(query = '') { return (await fetch(`http://${this.ip}:6060/metrics${query}`)).json(); }

  stop() {
    quiet('stop', '--time', '30', this.name);
    quiet('rm', '-f', '-v', this.name);
    for (const dir of [this.data, this.temp]) rmSync(dir, { recursive: true, force: true });
  }
}

// machine 是這台電腦當時的忙碌程度。多人共用，數字用來判斷結果可不可信。
const ticks = () => {
  const [user, nice, system, idle, iowait, ...rest] = readFileSync('/proc/stat', 'utf8').split('\n')[0].split(/\s+/).slice(1).map(Number);
  return { idle: idle + iowait, total: user + nice + system + idle + iowait + rest.slice(0, 3).reduce((a, b) => a + b, 0) };
};
export async function machine(ms = 500) {
  const a = ticks();
  await delay(ms);
  const b = ticks();
  return { load1: Number(readFileSync('/proc/loadavg', 'utf8').split(' ')[0]), busyPercent: Math.round(100 * (1 - (b.idle - a.idle) / (b.total - a.total))) };
}

export const files = (dir) => readdirSync(dir);
export const command = run;
