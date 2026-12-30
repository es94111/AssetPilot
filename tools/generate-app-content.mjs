#!/usr/bin/env node
// 把網頁才有的內容寫成 App 可以直接用的 Dart 檔，兩邊永遠是同一份文字。
//
//   npm run app:content            隱私權政策、服務條款、外部服務清單（legal_texts.dart）
//   npm run app:content -- --zones 另外更新時區清單與名稱（time_zones.dart）
//   加上 --check 檢查條款與教學內容是否同步
//
// 條款打包在 App 裡，沒有登入、沒有網路也看得到。
// 時區的名稱來自 Node 內建的 ICU，換一版 Node 就可能不同，所以要更新時才加 --zones，不在 CI 比對。
// 新的時區很久才會多一個，還沒列出的那幾個以代號顯示，照樣能用。
import fs from 'node:fs';
import path from 'node:path';
import services from '../lib/external-apis.json' with { type: 'json' };
import { COMMON_ZONES, zoneName } from '../components/features/settings/shared/zones.ts';
import { getTranslator } from '../lib/i18n/getDictionary.ts';
import { localeTag } from '../lib/i18n/localeTag.ts';
import { getLegalContent } from '../lib/i18n/publicLegalContent.ts';
import { compile, compileCard } from '../lib/guide/stage.ts';

const root = path.resolve(import.meta.dirname, '..');
const HEAD = '// 由 tools/generate-app-content.mjs 產生，不要手改。';
const text = (value) => (value == null ? 'null' : `'${value.replace(/[\\'$]/g, '\\$&').replace(/\n/g, '\\n')}'`);
const list = (items, indent, write) => (items.length ? `[\n${items.map((item) => `${indent}  ${write(item, `${indent}  `)},\n`).join('')}${indent}]` : '[]');

const block = ({ type, text: words = '', items = [] }, at) => `(type: ${text(type)}, text: ${text(words)}, items: ${list(items, at, text)})`;
const section = ({ title, blocks }, at) => `(title: ${text(title)}, blocks: ${list(blocks, at, block)})`;
const legal = (kind) => {
  const { title, subtitle, tocTitle, updatedLabel, sections, links } = getLegalContent(kind, getTranslator());
  return `(
  title: ${text(title)},
  subtitle: ${text(subtitle)},
  contents: ${text(tocTitle)},
  updated: ${text(updatedLabel)},
  sections: ${list(sections, '  ', section)},
  links: ${list(links, '  ', ({ href, label }) => `(href: ${text(href)}, label: ${text(label)})`)},
)`;
};

const texts = `${HEAD}
// 正本是 lib/i18n/publicLegalContent.ts 與 lib/external-apis.json。

/// 一段內容。[type] 是 \`p\`、\`h3\`、\`ul\`、\`note\` 或 \`warning\`，\`ul\` 的每一項在 [items]。
typedef LegalBlock = ({String type, String text, List<String> items});
typedef LegalSection = ({String title, List<LegalBlock> blocks});
typedef LegalText = ({
  String title,
  String subtitle,
  String contents,
  String updated,
  List<LegalSection> sections,
  List<({String href, String label})> links,
});

/// 會連到的外部服務。[attribution] 是規定要標示的來源。
typedef OutsideService = ({
  String name,
  String description,
  String url,
  String? attribution,
  String category,
});

const LegalText legalPrivacy = ${legal('privacy')};

const LegalText legalTerms = ${legal('terms')};

const List<OutsideService> outsideServices = ${list(services, '', (api) => `(name: ${text(api.name)}, description: ${text(api.description)}, url: ${text(api.url)}, attribution: ${text(api.attribution)}, category: ${text(api.category)})`)};
`;

const zones = () => `${HEAD}
// 清單、名稱與常用的那幾個和網頁相同，見 components/features/settings/shared/zones.ts。

/// 台灣使用者最常選的，排在最前面。
const commonTimeZones = ${list(COMMON_ZONES, '', text)};

/// 全部可以選的時區與中文名稱，順序和網頁相同。
const timeZoneNames = {
${Intl.supportedValuesOf('timeZone').map((zone) => `  ${text(zone)}: ${text(zoneName(zone, localeTag('zh-TW')))},\n`).join('')}};
`;

// 教學以共同的 JSON 為準，App 離線時也能瀏覽與查找。
const lessons = JSON.parse(fs.readFileSync(path.join(root, 'shared/guide/lessons.json'), 'utf8'));
const course = `${HEAD}
typedef GuideLessonData = ({
  String id, String group, String title, String path, String web, String app,
  List<String> steps, String result, String scene, bool admin,
});

const guideLessons = <GuideLessonData>${list(lessons, '', (lesson, at) => `(
    id: ${text(lesson.id)}, group: ${text(lesson.group)}, title: ${text(lesson.title)},
    path: ${text(lesson.path)}, web: ${text(lesson.web)}, app: ${text(lesson.app)},
    steps: ${list(lesson.steps, at + '  ', text)},
    result: ${text(lesson.result)}, scene: ${text(lesson.scene)}, admin: ${lesson.admin === true},
  )`)};
`;
// 教學的動畫：劇本只排一次，網頁直接用同一份 stage.ts，App 拿排好的結果。
const read = (name) => JSON.parse(fs.readFileSync(path.join(root, 'shared/guide', name), 'utf8'));
const scenes = read('scenes.json'), cards = read('cards.json'), films = new Map();
for (const lesson of lessons) if (scenes[lesson.id]) films.set(lesson.id, compile(scenes[lesson.id], lesson.steps));
for (const [name, scene] of Object.entries(cards)) {
  // 起步清單可以不照順序做，所以每件事都排好「已經完成幾件」的版本。
  const counts = scene.flight !== 'list' || scene.stay || name === 'recorded' ? [0] : name === 'done' ? [3] : [1, 2, 3];
  for (const done of counts) films.set(`card-${name}${counts.length > 1 ? `-${done}` : ''}`, compileCard(scene, done));
}
const filmFolder = path.join(root, 'mobile/assets/guide');
const wantedFilms = new Map([...films].map(([name, film]) => [`${name}.json`, JSON.stringify(film) + '\n']));
if (process.argv.includes('--check')) {
  const have = fs.existsSync(filmFolder) ? fs.readdirSync(filmFolder) : [];
  if (have.length !== wantedFilms.size || have.some((name) => fs.readFileSync(path.join(filmFolder, name), 'utf8') !== wantedFilms.get(name))) {
    console.error('App 的教學動畫和劇本不一樣，請執行 npm run app:content。');
    process.exit(1);
  }
  console.log(`App 和網頁共用 ${wantedFilms.size} 段教學動畫。`);
} else {
  fs.rmSync(filmFolder, { recursive: true, force: true });
  fs.mkdirSync(filmFolder, { recursive: true });
  for (const [name, body] of wantedFilms) fs.writeFileSync(path.join(filmFolder, name), body);
}

const courseFile = path.join(root, 'mobile/lib/generated/guide_lessons.dart');
if (process.argv.includes('--check')) {
  if (!fs.existsSync(courseFile) || fs.readFileSync(courseFile, 'utf8').replaceAll('\r\n', '\n') !== course) {
    console.error('App 的教學和網頁不一樣，請執行 npm run app:content。');
    process.exit(1);
  }
  console.log('App 和網頁共用 ' + lessons.length + ' 個教學主題。');
} else {
  fs.writeFileSync(courseFile, course);
}

const file = path.join(root, 'mobile/lib/generated/legal_texts.dart');
if (process.argv.includes('--check')) {
  if (!fs.existsSync(file) || fs.readFileSync(file, 'utf8').replaceAll('\r\n', '\n') !== texts) {
    console.error('App 的條款和網頁不一樣，請執行 npm run app:content。');
    process.exit(1);
  }
  console.log('App 的條款和網頁相同。');
} else {
  fs.writeFileSync(file, texts);
  if (process.argv.includes('--zones')) fs.writeFileSync(path.join(root, 'mobile/lib/generated/time_zones.dart'), zones());
}
