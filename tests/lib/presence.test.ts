import assert from 'node:assert/strict';
import { globSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import test from 'node:test';

const ROOT = join(import.meta.dirname, '..', '..');
const files = globSync('{app,components}/**/*.tsx', { cwd: ROOT }).filter((file) => !file.endsWith('ui/Presence.tsx')).map((file) => ({ file, code: readFileSync(join(ROOT, file), 'utf8') }));

/** 元素前面緊接著什麼：return 是整個元件就是它，&& 是有條件才放進畫面。 */
const before = (code: string, at: number) => /(return|&&)\s*\(?\s*$/.exec(code.slice(Math.max(0, at - 60), at))?.[1];
const ownerOf = (code: string, at: number) => [...code.slice(0, at).matchAll(/^(?:export )?(?:default )?function (\w+)/gm)].at(-1)?.[1];
const kept = (code: string, at: number) => code.lastIndexOf('<Presence', at) > code.lastIndexOf('</Presence>', at);

/** 這個檔案裡的 name 寫在哪個檔案。同名的元件很多，要照匯入的路徑找。 */
function homeOf(name: string, file: string, code: string) {
  const from = new RegExp(`import [^;]*\\b${name}\\b[^;]*from ['"]([^'"]+)['"]`).exec(code)?.[1];
  return !from ? file : `${from.startsWith('@/') ? from.slice(2) : join(dirname(file), from)}.tsx`;
}

test('放進畫面就打開的面板與對話框，都包在 <Presence> 裡，關閉時才有離場動畫', () => {
  // 寫死 open 的那些，以及整個元件就是它們的元件，記成「檔案:名稱」。
  const popups = new Set<string>(), missing: string[] = [];
  const uses = function* (file: string, code: string) {
    for (const match of code.matchAll(/<(Sheet|Dialog)\s+open(?=[\s>])|<([A-Z]\w+)(?=[\s/>])/g)) {
      if (match[1] || popups.has(`${homeOf(match[2], file, code)}:${match[2]}`)) yield { at: match.index, name: match[1] ?? match[2] };
    }
  };
  for (let size = -1; size < popups.size;) {
    size = popups.size;
    for (const { file, code } of files) for (const { at } of uses(file, code)) if (before(code, at) === 'return') popups.add(`${file}:${ownerOf(code, at)}`);
  }
  for (const { file, code } of files) for (const { at, name } of uses(file, code)) {
    if (before(code, at) === '&&' && !kept(code, at)) missing.push(`${file}:${code.slice(0, at).split('\n').length} <${name}>`);
  }
  assert.ok(popups.size > 25, `只認出 ${popups.size} 個，掃描的規則可能失效了`);
  assert.deepEqual(missing, []);
});
