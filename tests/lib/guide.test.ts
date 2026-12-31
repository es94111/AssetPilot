import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import test from 'node:test';
import { MORE_PATH, SECTIONS } from '../../components/layout/navigation.ts';
import { zhTW } from '../../lib/i18n/dictionaries/zh-TW.ts';

type Lesson = {
  id: string; group: string; title: string; web: string; app: string;
  steps: string[]; result: string; path: string; scene: string; admin?: boolean;
};
const lessons: Lesson[] = JSON.parse(readFileSync(new URL('../../shared/guide/lessons.json', import.meta.url), 'utf8'));

test('網頁各區、分頁與更多都有對應權限的使用教學', () => {
  const destinations = new Map<string, boolean>([[MORE_PATH, false]]);
  for (const section of SECTIONS) {
    destinations.set(section.path, false);
    for (const tab of section.tabs) destinations.set(tab.path, Boolean(tab.admin));
  }
  for (const [path, admin] of destinations) {
    assert.ok(lessons.some(lesson => lesson.path === path && Boolean(lesson.admin) === admin), path);
    if (admin) assert.ok(lessons.filter(lesson => lesson.path === path).every(lesson => lesson.admin === true), path);
  }
});

test('各課具備兩端入口、三個步驟、可核對的結果及獨立的進度紀錄', () => {
  const seen = new Set<string>();
  for (const lesson of lessons) {
    assert.match(lesson.id, /^[a-z][a-z0-9-]*$/);
    assert.ok(!seen.has(lesson.id), lesson.id);
    seen.add(lesson.id);
    assert.equal(lesson.steps.length, 3, lesson.id);
    assert.equal(new Set(lesson.steps).size, 3, lesson.id);
    for (const part of [lesson.title, lesson.group, lesson.app, lesson.web, lesson.scene, ...lesson.steps, lesson.result]) {
      assert.ok(part.trim(), lesson.id);
    }
    if (lesson.path === '') continue; // 只在手機上提供的功能
    assert.match(lesson.path, /^\/[a-z0-9-]+(?:\/[a-z0-9-]+)*$/);
    assert.ok(['app/(shell)', 'app'].some(folder => existsSync(
      new URL('../../' + folder + lesson.path + '/page.tsx', import.meta.url),
    )), lesson.id);
  }
});

/** 這個平台的畫面上真的有的字。網頁看打包給網頁的字典，App 看打包給 App 的。 */
const onWeb = new Set<string>(), onApp = new Set<string>();
(function collect(node: unknown) { if (typeof node === 'string') onWeb.add(node); else if (node && typeof node === 'object') Object.values(node).forEach(collect); })(zhTW);
for (const [key, value] of Object.entries(JSON.parse(readFileSync(new URL('../../mobile/lib/generated/l10n/arb/app_zh_Hant_TW.arb', import.meta.url), 'utf8')))) if (!key.startsWith('@') && typeof value === 'string') onApp.add(value);

/** 不在字典裡的：手機和瀏覽器的、使用者自己取的、一開始就放好的分類，還有伺服器產生的授權頁。新增以前先想想能不能改用畫面上的名稱。 */
const OTHERS = new Set(['我們家', '旅行', '午餐', '允許', '捷徑', '加入主畫面', '允許連接']);
/** 有幾筆這種會變的句子，寫其中一段就好。 */
const shows = (screen: Set<string>, word: string) => screen.has(word) || [...screen].some((text) => text.includes('{') && text.includes(word));
const quoted = (text: string) => [...text.matchAll(/「([^」]+)」/g)].map((match) => match[1]);

test('課文用「」框起來的字，兩個平台的畫面上都找得到；只有一邊有的要說是哪一邊', () => {
  const wrong: string[] = [], used = new Set<string>();
  for (const lesson of lessons) {
    // 只有一個平台有的課，另一邊的入口寫的是「只有……」。
    const only = /^(只有|這項設定在)/.test(lesson.web) ? 'app' : /^(只有|直接開啟)/.test(lesson.app) ? 'web' : '';
    for (const line of [...lesson.steps, lesson.result]) for (const word of quoted(line)) {
      if (OTHERS.has(word)) { used.add(word); continue; }
      const before = line.slice(0, line.indexOf(`「${word}」`));
      if (only !== 'app' && !shows(onWeb, word) && !before.includes('App') && !before.includes('手機')) wrong.push(`${lesson.id}：網頁沒有「${word}」`);
      if (only !== 'web' && !shows(onApp, word) && !before.includes('網頁') && !before.includes('電腦')) wrong.push(`${lesson.id}：App 沒有「${word}」`);
    }
  }
  assert.deepEqual(wrong, []);
  assert.deepEqual([...OTHERS].filter((word) => !used.has(word)), [], '清單裡有沒用到的字');
});
