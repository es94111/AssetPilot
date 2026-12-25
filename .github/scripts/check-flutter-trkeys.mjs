// Every static trKey('...') in the Flutter app and its tests must name a key
// of the shared zh-Hant-TW source ARB.
import fs from 'node:fs';
import path from 'node:path';

const root = process.cwd();
const sourceArb = JSON.parse(
  fs.readFileSync(path.join(root, 'shared/i18n/app_zh_Hant_TW.arb'), 'utf8'),
);
// 標成只有網頁用的不會放進 App，由 tools/i18n-usage.mjs 標記。
const keys = new Set(Object.keys(sourceArb).filter((key) => !key.startsWith('@') && sourceArb[`@${key}`]?.['x-only'] !== 'web'));
const files = [];

function walk(dir) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const file = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(file);
    else if (entry.isFile() && file.endsWith('.dart')) files.push(file);
  }
}

walk(path.join(root, 'mobile/lib'));
walk(path.join(root, 'mobile/test'));

const missing = [];
let count = 0;
const trKeyPattern = /trKey\(\s*'([^']+)'/g;

for (const file of files) {
  const text = fs.readFileSync(file, 'utf8');
  for (const match of text.matchAll(trKeyPattern)) {
    count += 1;
    if (!keys.has(match[1])) {
      missing.push(`${path.relative(root, file)}: ${match[1]}`);
    }
  }
}

if (missing.length > 0) {
  console.error(`Missing Flutter trKey keys:\n${missing.join('\n')}`);
  process.exit(1);
}

console.log(`Flutter trKey keys all found: ${count} references.`);
