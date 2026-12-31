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

/** 示範用的店名、人名、品項、帳戶與檔案。 */
const SAMPLE = [
  '全家', '全聯', '巷口早餐', '巷口熱炒', '三菜一湯', '買菜', '咖啡', '點心', '牛奶', '洗碗精', '機票', '旅館', '房租', '水電費', '日本旅行', '餐飲預算超標了', '刷卡通知：全家 65 元',
  '餐飲', '午餐', '晚餐', '宵夜', '捷運', '薪資', '獎金', '旅行', '食材', '日用品', '交通', '居住', '薪轉戶', '回饋卡', '範例公司', '範例 ETF', '2,430', '3 張發票', '全家的發票', '11–12 月', '9–10 月', '餐飲 · 本月 · 42 筆', '薪轉戶 → 現金',
  '小美', '我們家', '阿宏 邀請你一起記帳', 'you@example.com', 'mei@example.com', 'aunt@example.com', 'someone@else.tw', '我的手機', 'iPhone', '家裡的自動化', '每週一 08:00', '已經寄到 you@example.com',
  '銀行明細 12 月.csv', '我的資料.zip', '以前的帳.csv', 'transactions-20261231.xlsx',
];
/** 不是我們的畫面：信件、手機系統、瀏覽器、別的 App，還有由 Go 產生的授權頁。 */
const OUTSIDE = [
  '邀請信', 'iPhone 主畫面', 'iPhone 的「捷徑」', '收到付款通知時', '傳給 AssetPilot', '手機會再問一次', '「AssetPilot」想傳送通知', '不允許', '允許', '在這台裝置確認', '用指紋、臉部或螢幕鎖確認',
  '手機瀏覽器', '主畫面', '從主畫面打開', '加入主畫面', '下載項目', '原本的記帳 App', '電話', '相機', '地圖', 'AssetPilot', 'AssetPilot：本月支出', '讓 ChatGPT 看你的帳本？', '你的帳號', '允許連接', 'ChatGPT',
];
/** 畫面上的句子太長，教學改寫過；或是只有教學才有的說明。新增前先想想能不能直接用畫面上的字。 */
const EXPLAIN = [
  '沒點信也行，用同一個信箱登入就看得到', '先點要換的那一格，再選要放的頁面', '現在沒有網路', '連上網路了', '已經連上發票存摺', '收據照片', '成本', '第 1 期本金', '第 1 期利息', '點線是我的成本 580', '實線是市值，虛線是投入的錢',
  '顏色越深，那天花得越多', '收入 52,000 · 支出 46,300 · 結餘 5,700', '現在有 1 種', '現在有 2 種', '印出來，或放進密碼管理工具', '帳單、預算和股利有消息時會跳出來', '會分享店名、金額、時間', '會遮住卡號和帳號', '大約略過 2 筆', '裡面是真正的金額，收在安全的地方',
  '貼到 ChatGPT 或 Claude 的「連接器」', '38 檔裡更新了 37 檔', '連線成功', '還原得回來才算備份', '1. 拿最新一份備份', '2. 還原到測試用的主機', '3. 登入看看帳目對不對', '還原會蓋掉現在的全部資料', '離到期還有多久', '憑證到期', '到期前 30 天換一份新的',
];

test('動畫裡的標題、按鈕、欄位和說明，畫面上真的有這個字', () => {
  const written = Object.entries(JSON.parse(read('shared/i18n/app_zh_Hant_TW.arb')) as Record<string, unknown>).filter(([key, value]) => !key.startsWith('@') && typeof value === 'string').map(([, value]) => bare(value as string));
  const words = new Set(written), allowed = new Set([...SAMPLE, ...OUTSIDE, ...EXPLAIN]), used = new Set<string>();
  // 有 {} 的換成任意字。只剩一兩個字的不算，不然什麼都會符合。
  const shapes = written.filter(word => word.includes('{') && word.replace(/\{[^}]+\}/g, '').trim().length >= 2).map(word => new RegExp('^' + word.replace(/[.*+?^$()|[\]\\]/g, '\\$&').replace(/\{[^}]+\}/g, '.+') + '$'));
  const real = (word: string) => words.has(bare(word)) || shapes.some(shape => shape.test(bare(word)));
  for (const [id, scene] of Object.entries(scenes)) for (const { title = '', items } of scene.views) {
    const table = items.flatMap(item => (item.table as string[][] | undefined) ?? []);
    const shown = [title, ...items.flatMap(item => ['button', 'act', 'tabs', 'chips', 'field', 'switch', 'search', 'stat', 'bar', 'note', 'text', 'row', 'file', 'tiles', 'nav'].flatMap(kind => item[kind] ?? []) as string[]), ...table.map(line => line[0])];
    for (const value of shown) {
      const word = value.replace(/^[a-z][a-z0-9-]* (?=.)/, '');
      if (word === '+' || real(word)) continue;
      assert.ok(allowed.has(word), `${id}：畫面上沒有「${word}」。改成畫面上的字，或寫進上面的清單`);
      used.add(word);
    }
  }
  assert.deepEqual([...allowed].filter(word => !used.has(word)), [], '清單裡有沒用到的字');
});
/** 句子放在一行裡時不寫句號。 */
const bare = (word: string) => word.replace(/。$/, '');

test('月曆的日期和星期都是真的，也不寫會過期的版本號', () => {
  const text = JSON.stringify(scenes);
  assert.doesNotMatch(text, /(?<![\d.])\d+\.\d+\.\d+(?![\d.])/, '版本號下一版就錯了');
  let calendars = 0;
  for (const [id, scene] of Object.entries(scenes)) for (const { items } of scene.views) for (const item of items) if (item.month) {
    const [, year, month] = /^(\d+) 年 (\d+) 月$/.exec(item.name as string)!.map(Number), { first, days } = item.month as { first: number; days: number };
    assert.deepEqual([first, days], [(new Date(Date.UTC(year, month - 1, 1)).getUTCDay() + 6) % 7, new Date(Date.UTC(year, month, 0)).getUTCDate()], `${id}：${item.name}`);
    calendars += 1;
  }
  assert.ok(calendars > 0);
  assert.match(text, /9\/5 週六/);
  assert.equal(new Date(Date.UTC(2026, 8, 5)).getUTCDay(), 6);
});
