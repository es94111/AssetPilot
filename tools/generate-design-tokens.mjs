#!/usr/bin/env node
// 由 shared/design/tokens.json 產生網頁的 app/tokens.css 與 App 的 design_tokens.dart，並檢查對比與色弱的分辨度。
// 帳戶種類的順序、圖示與顏色（account-kinds.json）也從這裡產生兩邊的檔案。
// 報表信由伺服器產生，用的顏色寫到 server/internal/design/design.json。信件只有亮色。
// 用法：npm run design:generate；加上 --check 只檢查產生的檔案是不是最新的。
import fs from 'node:fs';
import path from 'node:path';

const root = path.resolve(import.meta.dirname, '..');
const tokens = JSON.parse(fs.readFileSync(path.join(root, 'shared/design/tokens.json'), 'utf8'));
const MODES = ['light', 'dark'];
const SKIES = ['dawn', 'day', 'dusk', 'night'];
const color = Object.fromEntries(MODES.map((mode) => [mode, Object.fromEntries(Object.entries(tokens.color).map(([name, value]) => [name, value[mode]]))]));

// ── 檢查 ────────────────────────────────────────────────────────

const problems = [];
const rgb = (hex) => {
  if (!/^#[0-9a-f]{6}$/.test(hex)) throw new Error(`請寫 6 位小寫色碼：${hex}`);
  return [1, 3, 5].map((at) => parseInt(hex.slice(at, at + 2), 16) / 255);
};
const linear = (channels) => channels.map((c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4));
const luminance = (channels) => linear(channels).reduce((sum, c, i) => sum + c * [0.2126, 0.7152, 0.0722][i], 0);
const contrast = (a, b) => {
  const [low, high] = [luminance(a), luminance(b)].sort((x, y) => x - y);
  return (high + 0.05) / (low + 0.05);
};
const need = (label, value, least) => value < least && problems.push(`${label}：${value.toFixed(2)}，至少要 ${least}`);

const GROUNDS = ['bg', 'surface', 'surface2', 'raised', 'fresh'];
const TEXTS = ['text', 'text2', 'text3', 'accentText', 'income', 'up', 'down', 'warn', 'danger'];
const CATEGORIES = Array.from({ length: 10 }, (_, i) => `cat${i + 1}`);
const PAIRS = [
  ...TEXTS.flatMap((text) => GROUNDS.map((ground) => [text, ground, 4.5])),
  ['onAccent', 'accent', 4.5], ['accentText', 'accentSoft', 4.5], ['text', 'accentSoft', 4.5], ['up', 'upSoft', 4.5], ['down', 'downSoft', 4.5],
  ['warn', 'warnSoft', 4.5], ['text', 'warnSoft', 4.5], ['danger', 'dangerSoft', 4.5],
  ...['lineStrong', 'focus'].flatMap((line) => ['bg', 'surface'].map((ground) => [line, ground, 3])),
  ...['expenseChart', ...CATEGORIES, 'catOther'].map((mark) => [mark, 'surface', 3]),
];
for (const mode of MODES) {
  const c = color[mode];
  for (const [front, back, least] of PAIRS) need(`${mode} ${front} 放在 ${back}`, contrast(rgb(c[front]), rgb(c[back])), least);
  need(`${mode} 白字放在 dangerSolid`, contrast([1, 1, 1], rgb(c.dangerSolid)), 4.5);
}

/** 大數字變動時亮一下的底色。晚上的天空是深的、字是白的，淺色主題也要用深色的那一個。 */
const skyFresh = (name) => tokens.color.fresh[name === 'night' ? 'dark' : 'light'];
for (const name of SKIES) need(`天空 ${name} 的文字放在標示的底色`, contrast(rgb(tokens.sky[name].text), rgb(skyFresh(name))), 4.5);

// 天空上的文字要在每一段漸層、雲與遠山上都讀得清楚。
const mix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t);
for (const name of SKIES) {
  const sky = tokens.sky[name];
  const stops = sky.stops.map(([hex]) => rgb(hex));
  const gradient = stops.slice(1).flatMap((stop, i) => Array.from({ length: 25 }, (_, step) => mix(stops[i], stop, step / 24)));
  const grounds = [...gradient, ...gradient.map((ground) => mix(ground, [1, 1, 1], name === 'night' ? 0.06 : 0.45)), rgb(sky.ridgeFar), rgb(sky.ridgeNear)];
  for (const [key, least] of [['text', 4.5], ['text2', 4.5], ['route', 3], ['routeSoft', 3]]) {
    need(`天空 ${name} 的 ${key}`, Math.min(...grounds.map((ground) => contrast(rgb(sky[key]), ground))), least);
  }
}

// 分類色：相鄰兩色與前五色，在紅色盲與綠色盲下仍要分得開（Machado 2009，OKLab 距離 × 100）。
const VISION = [
  [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]],
  [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.01182, 0.04294, 0.968881]],
];
const oklab = (channels) => {
  const [r, g, b] = channels.map((c) => Math.max(0, c));
  const [l, m, s] = [[0.4122214708, 0.5363325363, 0.0514459929], [0.2119034982, 0.6806995451, 0.1073969566], [0.0883024619, 0.2817188376, 0.6299787005]].map((k) => Math.cbrt(k[0] * r + k[1] * g + k[2] * b));
  return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s];
};
const distance = (a, b, vision) => {
  const [x, y] = [a, b].map((hex) => { const c = linear(rgb(hex)); return oklab(vision.map((row) => row.reduce((sum, k, i) => sum + k * c[i], 0))); });
  return 100 * Math.hypot(...x.map((v, i) => v - y[i]));
};
for (const mode of MODES) {
  const list = CATEGORIES.map((name) => color[mode][name]);
  const pairs = [...list.slice(1).map((next, i) => [i, i + 1]), ...[0, 1, 2, 3, 4].flatMap((a) => [0, 1, 2, 3, 4].filter((b) => b > a).map((b) => [a, b]))];
  for (const [a, b] of pairs) for (const vision of VISION) need(`${mode} 分類色 ${a + 1} 與 ${b + 1} 在色弱模擬下`, distance(list[a], list[b], vision), 8);
}
if (problems.length) {
  console.error(`設計數值沒有通過檢查：\n- ${[...new Set(problems)].join('\n- ')}`);
  process.exit(1);
}

// ── 網頁 ────────────────────────────────────────────────────────

const HEAD = '由 tools/generate-design-tokens.mjs 從 shared/design/tokens.json 產生，不要手改。';
const kebab = (name) => name.replace(/([A-Z])/g, (letter) => `-${letter.toLowerCase()}`).replace(/([a-z])(\d)/g, '$1$2');
const rem = (px) => `${+(px / 16).toFixed(4)}rem`;
const alpha = (hex, a) => `rgb(${rgb(hex).map((c) => Math.round(c * 255)).join(' ')} / ${+(a * 100).toFixed(1)}%)`;
const shadow = (layers) => layers.map(([x, y, blur, hex, a]) => `${x}px ${y}px ${blur}px ${alpha(hex, a)}`).join(', ');
const block = (selector, entries) => `${selector} {\n${entries.map(([name, value]) => `  --${name}: ${value};`).join('\n')}\n}\n`;
const css = [
  `/* ${HEAD} */`,
  block(':root', [
    ...Object.entries(color.light).map(([name, value]) => [kebab(name), value]),
    ['page-tint', tokens.pageTint.light], ['plane-wing', tokens.plane.wing], ['plane-body', tokens.plane.body], ['plane-line', tokens.plane.lineLight],
    ['shadow-card', shadow(tokens.shadow.card)], ['shadow-float', shadow(tokens.shadow.float)],
    ...Object.entries(tokens.radius).map(([name, value]) => [`r-${name}`, `${value}px`]),
    ...Object.entries(tokens.type).map(([name, t]) => [`t-${kebab(name)}`, `${t.weight} ${rem(t.size)}/${rem(t.line)} var(--font)`]),
    ...Object.entries(tokens.motion).filter(([name]) => name !== 'ease').map(([name, value]) => [`m-${name}`, `${value}ms`]),
    ['ease', `cubic-bezier(${tokens.motion.ease.join(', ')})`],
    ...Object.entries(tokens.layout).map(([name, value]) => [`l-${kebab(name)}`, `${value}px`]),
  ]),
  block('.dark-mode', [
    ...Object.entries(color.dark).map(([name, value]) => [kebab(name), value]),
    ['page-tint', tokens.pageTint.dark], ['plane-line', tokens.plane.lineDark], ['shadow-card', 'none'], ['shadow-float', shadow(tokens.shadow.floatDark)],
  ]),
  ...SKIES.map((name) => {
    const sky = tokens.sky[name];
    return block(`[data-sky="${name}"]`, [
      ['sky', `linear-gradient(180deg, ${sky.stops.map(([hex, at]) => `${hex} ${at}%`).join(', ')})`],
      ['sky-text', sky.text], ['sky-text2', sky.text2], ['sky-fresh', skyFresh(name)], ['route', sky.route], ['route-soft', sky.routeSoft], ['ridge-far', sky.ridgeFar], ['ridge-near', sky.ridgeNear],
    ]);
  }),
].join('\n');

const skyHours = `// ${HEAD}
export type SkyName = ${SKIES.map((name) => `'${name}'`).join(' | ')};

/** 每種天空從幾點開始。hour 是帳本時區的時間，可以有小數。 */
export function skyAt(hour: number): SkyName {
${['night', 'dusk', 'day', 'dawn'].map((name) => `  if (hour >= ${tokens.sky.hours[name][0]}) return '${name}';`).join('\n')}
  return 'night';
}

/** 動畫的毫秒數與曲線。不要從 CSS 變數讀：正式版的 CSS 會把 150ms 縮成 .15s。 */
export const MOTION = { ${Object.entries(tokens.motion).filter(([name]) => name !== 'ease').map(([name, value]) => `${name}: ${value}`).join(', ')}, ease: 'cubic-bezier(${tokens.motion.ease.join(', ')})' } as const;

export const CATEGORY_COLORS = [${CATEGORIES.map((name) => `'var(--${name})'`).join(', ')}] as const;
`;

// ── App ─────────────────────────────────────────────────────────

const dartColor = (hex) => `Color(0xFF${hex.slice(1).toUpperCase()})`;
const num = (value) => (Number.isInteger(value) ? `${value}.0` : `${value}`);
const names = Object.keys(tokens.color);
const palette = (mode) => `  static const ${mode} = ApPalette(\n${names.map((name) => `    ${name}: ${dartColor(color[mode][name])},`).join('\n')}\n    pageTint: ${dartColor(tokens.pageTint[mode])},\n    planeLine: ${dartColor(tokens.plane[mode === 'light' ? 'lineLight' : 'lineDark'])},\n  );`;
const dart = `// ${HEAD}
// ignore_for_file: public_member_api_docs
import 'package:flutter/animation.dart' show Cubic;
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart';

/// 顏色只用用途名稱取用。每個名稱的用途寫在 shared/design/tokens.json。
@immutable
class ApPalette {
${names.map((name) => `  /// ${tokens.color[name].use}\n  final Color ${name};`).join('\n')}
  final Color pageTint;
  final Color planeLine;

  const ApPalette({
${[...names, 'pageTint', 'planeLine'].map((name) => `    required this.${name},`).join('\n')}
  });

${MODES.map(palette).join('\n\n')}

  /// 分類色 1～10，順序固定。
  List<Color> get categories => [${CATEGORIES.join(', ')}];

  static ApPalette lerp(ApPalette a, ApPalette b, double t) => ApPalette(
${[...names, 'pageTint', 'planeLine'].map((name) => `    ${name}: Color.lerp(a.${name}, b.${name}, t)!,`).join('\n')}
  );
}

/// 首頁的天空。
@immutable
class ApSky {
  final List<Color> colors;
  final List<double> stops;
  final Color text;
  final Color text2;
  final Color route;
  final Color routeSoft;
  final Color ridgeFar;
  final Color ridgeNear;

  const ApSky._(
    this.colors,
    this.stops,
    this.text,
    this.text2,
    this.route,
    this.routeSoft,
    this.ridgeFar,
    this.ridgeNear,
  );

${SKIES.map((name) => {
  const sky = tokens.sky[name];
  return `  static const ${name} = ApSky._(\n    [\n${sky.stops.map(([hex]) => `      ${dartColor(hex)},`).join('\n')}\n    ],\n    [${sky.stops.map(([, at]) => num(at / 100)).join(', ')}],\n${['text', 'text2', 'route', 'routeSoft', 'ridgeFar', 'ridgeNear'].map((key) => `    ${dartColor(sky[key])},`).join('\n')}\n  );`;
}).join('\n\n')}

  static const planeWing = ${dartColor(tokens.plane.wing)};
  static const planeBody = ${dartColor(tokens.plane.body)};

  /// 每種天空從幾點開始。[hour] 是帳本時區的時間，可以有小數。
  static ApSky at(double hour) => switch (hour) {
${['night', 'dusk', 'day', 'dawn'].map((name) => `    >= ${num(tokens.sky.hours[name][0])} => ${name},`).join('\n')}
    _ => night,
  };
}

/// 字級。行高是倍數，數字一律等寬。
abstract final class ApType {
${Object.entries(tokens.type).map(([name, t]) => `  static const ${name} = TextStyle(\n    fontSize: ${num(t.size)},\n    height: ${t.line} / ${t.size},\n    fontWeight: FontWeight.w${t.weight},\n    fontFeatures: [FontFeature.tabularFigures()],\n  );`).join('\n')}
}

abstract final class ApCorner {
${Object.entries(tokens.radius).map(([name, value]) => `  static const double ${name} = ${num(value)};`).join('\n')}
}

abstract final class ApTime {
${Object.entries(tokens.motion).filter(([name]) => name !== 'ease').map(([name, value]) => `  static const ${name} = Duration(milliseconds: ${value});`).join('\n')}
  static const ease = Cubic(${tokens.motion.ease.map(num).join(', ')});
}

abstract final class ApLayout {
${Object.entries(tokens.layout).map(([name, value]) => `  static const double ${name} = ${num(value)};`).join('\n')}
}

abstract final class ApShadow {
${Object.entries(tokens.shadow).map(([name, layers]) => `  static const ${name} = [\n${layers.map(([x, y, blur, hex, a]) => `    BoxShadow(\n      color: Color(0x${Math.round(a * 255).toString(16).padStart(2, '0').toUpperCase()}${hex.slice(1).toUpperCase()}),\n      offset: Offset(${num(x)}, ${num(y)}),\n      blurRadius: ${num(blur)},\n    ),`).join('\n')}\n  ];`).join('\n')}
}
`;

// ── 帳戶種類 ────────────────────────────────────────────────────

const accounts = JSON.parse(fs.readFileSync(path.join(root, 'shared/design/account-kinds.json'), 'utf8'));
const KINDS_HEAD = HEAD.replace('tokens.json', 'account-kinds.json');
const allKinds = [...accounts.kinds, accounts.other];
for (const { id, group, icon, tone } of allKinds) {
  if (!accounts.groups.includes(group) || !/^[a-z0-9-]+$/.test(icon) || !Number.isInteger(tone) || tone < 0 || tone > 10) throw new Error(`帳戶種類 ${id} 的分組、圖示或顏色不對`);
}
const union = (names) => names.map((name) => `'${name}'`).join(' | ');
const kindTs = ({ id, group, icon, tone }) => `{ id: '${id}', group: '${group}', icon: '${icon}', tone: ${tone} }`;
const kindsTs = `// ${KINDS_HEAD}
/** 清單的分組，順序就是畫面的順序。停用的信用卡一律在 inactive。 */
export type AccountGroupId = ${union(accounts.groups)};
export type AccountKindId = ${union(accounts.kinds.map(({ id }) => id))};
/** Lucide 的圖示名稱。 */
export type AccountKindIcon = ${union([...new Set(allKinds.map(({ icon }) => icon))])};
export interface AccountKindStyle { id: AccountKindId | '${accounts.other.id}'; group: AccountGroupId; icon: AccountKindIcon; /** 分類色 1～10，0 是「其他」。 */ tone: 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 }

export const ACCOUNT_GROUPS: readonly AccountGroupId[] = [${accounts.groups.map((id) => `'${id}'`).join(', ')}];
/** 順序就是選單與清單的順序。 */
export const ACCOUNT_KINDS: readonly (AccountKindStyle & { id: AccountKindId })[] = [
${accounts.kinds.map((kind) => `  ${kindTs(kind)},`).join('\n')}
];
/** 舊資料裡不認得的種類。 */
export const OTHER_ACCOUNT_KIND: AccountKindStyle = ${kindTs(accounts.other)};
`;
const camel = (name) => name.replace(/-([a-z0-9])/g, (_, letter) => letter.toUpperCase());
const kindDart = ({ id, group, icon, tone }, indent) => `ApAccountKind(\n${indent}  id: '${id}',\n${indent}  group: '${group}',\n${indent}  iconName: '${icon}',\n${indent}  icon: ApIcons.${camel(icon)},\n${indent}  tone: ${tone},\n${indent})`;
const kindsDart = `// ${KINDS_HEAD}
import 'package:flutter/widgets.dart' show Color, IconData, immutable;

import '../ui/icons.dart';
import 'design_tokens.dart';

/// 帳戶種類的分組、圖示與顏色，和網頁相同。
@immutable
class ApAccountKind {
  const ApAccountKind({
    required this.id,
    required this.group,
    required this.iconName,
    required this.icon,
    required this.tone,
  });

  /// 帳戶的 \`category\`。
  final String id;

  /// [accountGroupIds] 其中一個。停用的信用卡不看這裡，一律是 \`inactive\`。
  final String group;

  /// Lucide 的名稱，例如 \`credit-card\`。
  final String iconName;
  final IconData icon;

  /// 1～10 是分類色，0 是「其他」。
  final int tone;

  Color color(ApPalette palette) =>
      tone == 0 ? palette.catOther : palette.categories[tone - 1];
}

/// 清單的分組，順序就是畫面的順序。
const accountGroupIds = [${accounts.groups.map((id) => `'${id}'`).join(', ')}];

/// 順序就是選單與清單的順序。
const accountKinds = [
${accounts.kinds.map((kind) => `  ${kindDart(kind, '  ')},`).join('\n')}
];

/// 舊資料裡不認得的種類。
const otherAccountKind = ${kindDart(accounts.other, '')};

ApAccountKind accountKindOf(String category) => accountKinds.firstWhere(
  (kind) => kind.id == category,
  orElse: () => otherAccountKind,
);
`;

// ── 伺服器 ──────────────────────────────────────────────────────

const categories = JSON.parse(fs.readFileSync(path.join(root, 'shared/design/categories.json'), 'utf8'));
const server = `${JSON.stringify({
  comment: HEAD,
  color: color.light,
  skies: SKIES.map((name) => ({ name, from: tokens.sky.hours[name][0], top: tokens.sky[name].stops[0][0], text: tokens.sky[name].text, text2: tokens.sky[name].text2 })),
  tones: categories.tones,
  oldDefaults: categories.oldDefaults,
}, null, 1)}\n`;

// ── 寫出 ────────────────────────────────────────────────────────

const files = { 'app/tokens.css': css, 'lib/generated/design.ts': skyHours, 'mobile/lib/generated/design_tokens.dart': dart, 'lib/generated/accountKinds.ts': kindsTs, 'mobile/lib/generated/account_kinds.dart': kindsDart, 'server/internal/design/design.json': server };
const stale = [];
for (const [name, content] of Object.entries(files)) {
  const file = path.join(root, name);
  const current = fs.existsSync(file) ? fs.readFileSync(file, 'utf8').replaceAll('\r\n', '\n') : '';
  if (current === content) continue;
  if (process.argv.includes('--check')) { stale.push(name); continue; }
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, content);
  console.log(`已更新 ${name}`);
}
if (stale.length) {
  console.error(`設計數值改過，請執行 npm run design:generate：\n- ${stale.join('\n- ')}`);
  process.exit(1);
}
