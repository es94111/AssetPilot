// 確認匯出的網頁沒有留下建置當時的日期。
//
// 靜態頁可能在建置幾個月後才被打開。這裡把時鐘往前撥 400 天再匯出一次，
// 和 web-dist（先執行 npm run build）相比，除了雜湊檔名以外都要相同。
//   node server/testdata/pages/build-time.mjs
import { spawnSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync, rmSync } from 'node:fs';
import path from 'node:path';

const now = 'web-dist', past = '.next/web-past';
const clock = `const D=Date,ago=400*864e5;globalThis.Date=class extends D{constructor(...a){a.length?super(...a):super(D.now()-ago)}static now(){return D.now()-ago}};`;
const built = spawnSync(process.execPath, ['tools/build-web.mjs', '--out', past], {
  stdio: ['ignore', 'ignore', 'inherit'], env: { ...process.env, NODE_OPTIONS: `--import=data:text/javascript,${encodeURIComponent(clock)}` },
});
if (built.status !== 0) process.exit(2);

const pages = readdirSync(now, { recursive: true }).filter((name) => /\.(html|txt)$/.test(name)).sort();
const buildID = (dir) => readdirSync(path.join(dir, '_next/static')).find((id) => existsSync(path.join(dir, '_next/static', id, '_buildManifest.js')));
const normal = (dir, name) => readFileSync(path.join(dir, name), 'utf8')
  .replace(/[\w-]+\.(js|css|woff2)/g, 'HASH.$1').replace(/__variable_[0-9a-f]+/g, 'FONT').replaceAll(buildID(dir).replaceAll('-', '_'), 'BUILD').replaceAll(buildID(dir), 'BUILD');
let bad = 0;
for (const name of pages) {
  const [a, b] = [normal(now, name), normal(past, name)];
  if (a === b) continue;
  let i = 0; while (a[i] === b[i]) i += 1;
  bad += 1;
  console.log(`✗ ${name}\n    現在：…${a.slice(Math.max(0, i - 80), i + 80)}\n    以前：…${b.slice(Math.max(0, i - 80), i + 80)}`);
}
rmSync(past, { recursive: true, force: true });
console.log(`檢查 ${pages.length} 個檔案，${bad} 個含有建置時間`);
process.exit(bad > 0 ? 1 : 0);
