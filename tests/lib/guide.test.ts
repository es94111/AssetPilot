import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import test from 'node:test';
import { MORE_PATH, SECTIONS } from '../../components/layout/navigation.ts';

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
