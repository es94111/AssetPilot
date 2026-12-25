// 登入前的天空：畫面出現以前執行的那段程式，要和 tokens.json 產生的 skyAt() 一致，授權頁與錯誤頁也要是同一份。
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { entrySkyScript } from '../../lib/entrySky.ts';
import { skyAt } from '../../lib/generated/design.ts';

function skyFrom(hour: number, dark: boolean): string {
  const dataset: { sky?: string } = {};
  class Clock { getHours() { return Math.floor(hour); } getMinutes() { return Math.round((hour % 1) * 60); } }
  new Function('Date', 'document', entrySkyScript)(Clock, {
    currentScript: { parentElement: { dataset } },
    documentElement: { classList: { contains: (name: string) => dark && name === 'dark-mode' } },
  });
  return dataset.sky!;
}

test('the sky before React starts matches the design tokens', () => {
  for (let quarter = 0; quarter < 96; quarter += 1) {
    const hour = quarter / 4;
    assert.equal(skyFrom(hour, false), skyAt(hour), `${hour} 點`);
    assert.equal(skyFrom(hour, true), 'night', `${hour} 點，深色主題`);
  }
});

for (const file of ['authorize', 'error']) test(`the ${file} page served by Go uses the same script and sky layers`, () => {
  const page = readFileSync(`server/internal/web/pages/${file}.html`, 'utf8');
  assert.ok(page.includes(`<script>${entrySkyScript}</script>`));
  const component = readFileSync('components/public/EntrySky.tsx', 'utf8');
  for (const name of ['entry-glow', 'entry-stars', 'entry-cloud', 'entry-ridge']) {
    const count = (text: string) => text.split(new RegExp(`(?:class|className)="${name}"`)).length;
    assert.equal(count(page), count(component), name);
  }
});

test('the consent page tells the truth about how long an unused connection lasts', () => {
  assert.match(readFileSync('server/internal/mcpauth/core.go', 'utf8'), /refreshTTL = 30 \* 24 \* time\.Hour/);
  assert.match(readFileSync('server/internal/web/pages/authorize.html', 'utf8'), /30 天沒有使用/);
});
