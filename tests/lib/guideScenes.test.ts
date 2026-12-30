import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { compile, compileCard, type Part, type Scene, type Timeline } from '../../lib/guide/stage.ts';

const read = (path: string) => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
const lessons: { id: string; steps: string[] }[] = JSON.parse(read('shared/guide/lessons.json'));
const scenes: Record<string, Scene> = JSON.parse(read('shared/guide/scenes.json'));
const cards: Record<string, Scene> = JSON.parse(read('shared/guide/cards.json'));

const films: [string, Timeline][] = lessons.map(lesson => [lesson.id, compile(scenes[lesson.id], lesson.steps)]);
const small: [string, Timeline][] = Object.entries(cards).flatMap(([name, scene]) => [0, 1, 2, 3].map((done): [string, Timeline] => [`${name}-${done}`, compileCard(scene, done)]));

function parts(timeline: Timeline): Part[] {
  const walk = (part: Part): Part[] => [part, ...(part.k === 'g' ? part.parts.flatMap(walk) : [])];
  return timeline.parts.flatMap(walk);
}

test('每一課都有自己的動畫，排得下，也沒有多出來的', () => {
  assert.deepEqual(Object.keys(scenes).sort(), lessons.map(lesson => lesson.id).sort());
  const seen = new Map<string, string>();
  for (const [id, film] of films) {
    const drawn = JSON.stringify(film.parts);
    assert.ok(!seen.has(drawn), `${id} 和 ${seen.get(drawn)} 演的一樣`);
    seen.set(drawn, id);
  }
});

test('每一步有時間看完，整段不拖太久，靜態畫面落在那一步裡', () => {
  for (const [id, film] of films) {
    assert.ok(film.total <= 15_000, `${id} 要 ${film.total} 毫秒`);
    film.steps.forEach((step, i) => {
      assert.ok(step.still - step.start >= 1500, `${id} 第 ${i + 1} 步太短`);
      assert.ok(step.still <= (film.steps[i + 1]?.start ?? film.total), id);
    });
  }
});

test('首頁引導卡在五秒內播完，不需要暫停鍵', () => {
  for (const [id, film] of small) assert.ok(film.total < 5000, `${id} 要 ${film.total} 毫秒`);
});

test('用到的圖示兩個平台都有，顏色都來自 tokens.json', () => {
  const web = read('components/features/guide/GuideStage.tsx'), app = read('mobile/lib/screens/entry/guide_stage.dart');
  const colors = new Set(Object.keys(JSON.parse(read('shared/design/tokens.json')).color));
  const table = (text: string, from: string) => new Set([...text.slice(text.indexOf(from)).split('};')[0].matchAll(/'?([a-z][a-z0-9-]*)'?:\s/g)].map(match => match[1]));
  const webIcons = table(web, 'STAGE_ICONS'), appIcons = table(app, 'guideIcons');
  const appColors = new Set([...app.matchAll(/'([A-Za-z0-9]+)': palette\.\w+/g)].map(match => match[1]));
  for (const [id, film] of [...films, ...small]) for (const part of parts(film)) {
    if (part.k === 'icon') { assert.ok(webIcons.has(part.name), `網頁少了 ${part.name}（${id}）`); assert.ok(appIcons.has(part.name), `App 少了 ${part.name}（${id}）`); }
    for (const tone of [part.k === 'box' ? part.fill : undefined, part.k === 'box' ? part.line : undefined, 'tone' in part ? part.tone : undefined]) {
      if (!tone) continue;
      const name = tone.split('/')[0];
      assert.ok(colors.has(name), `tokens.json 沒有 ${name}（${id}）`);
      assert.ok(appColors.has(name) || /^cat\d+$/.test(name), `App 少了顏色 ${name}（${id}）`);
    }
  }
});

test('動畫裡的字都在打包的字型裡，不會換成裝置的字', () => {
  const common = new Set([...read('tools/common-hanzi.txt')]);
  for (const [id, film] of [...films, ...small]) for (const part of parts(film)) {
    if (part.k === 'text') for (const c of part.t) if (c >= '\u3400' && c <= '\u9fff') assert.ok(common.has(c), `${id} 用了「${c}」`);
  }
});

test('動畫裡的按鈕、欄位、分頁和真的畫面同名', () => {
  const words = Object.entries(JSON.parse(read('shared/i18n/app_zh_Hant_TW.arb')) as Record<string, unknown>).filter(([key, value]) => !key.startsWith('@') && typeof value === 'string').map(([, value]) => value as string);
  // 有 {} 的換成任意字。只剩一兩個字的不算，不然什麼都會符合。
  const shapes = words.filter(word => word.includes('{') && word.replace(/\{[^}]+\}/g, '').trim().length >= 2).map(word => new RegExp('^' + word.replace(/[.*+?^$()|[\]\\]/g, '\\$&').replace(/\{[^}]+\}/g, '.+') + '$'));
  /** 不是介面文字：示範資料，或由 Go 產生的授權頁。新增前先想想能不能改用畫面上的名稱。 */
  const plain = new Set(['巷口熱炒', '三菜一湯', '食材', '日用品', '成本', '紅包', '其他支出', '2 月支出', 'CSV', 'Excel', '你的帳號', '允許連接', '晚點再說']);
  for (const [id, scene] of Object.entries(scenes)) for (const view of scene.views) for (const item of view.items) {
    for (const value of ['button', 'tabs', 'field', 'switch', 'search'].flatMap(kind => item[kind] ?? []) as string[]) {
      const word = value.replace(/^[a-z][a-z0-9-]* (?=.)/, '');
      assert.ok(words.includes(word) || plain.has(word) || shapes.some(shape => shape.test(word)), `${id}：介面上沒有「${word}」`);
    }
  }
});
