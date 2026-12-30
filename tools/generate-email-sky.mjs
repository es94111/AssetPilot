#!/usr/bin/env node
// 產生信件最上面的天空圖。顏色取自 shared/design/tokens.json，山、星星和飛機跟首頁的主視覺相同。
//
// 四個時段各一張給報表信，together 是兩架飛機，給邀請信與加入通知。
// 信箱不支援 SVG，所以先畫好 PNG，由 server/internal/letter 附在信裡。
// 圖的第一列就是天空最上面的顏色，信裡放文字的那一塊用同一個底色，看起來是同一片天空。
// 最前面的山是白色，下面直接接白色的卡片。
//
// 用法：npm run email:sky
import fs from 'node:fs';
import path from 'node:path';
import sharp from 'sharp';
import { CIRRUS, NARROW_ART, RIDGE_HEIGHT, STARS } from '../lib/skyArt.ts';

const root = path.resolve(import.meta.dirname, '..');
const { sky, plane } = JSON.parse(fs.readFileSync(path.join(root, 'shared/design/tokens.json'), 'utf8'));
const out = path.join(root, 'server/internal/letter/sky');

const WIDTH = 600, SCALE = 2;
const rgb = (hex) => [1, 3, 5].map((at) => parseInt(hex.slice(at, at + 2), 16));
const mix = (a, b, t) => `#${rgb(a).map((v, i) => Math.round(v + (rgb(b)[i] - v) * t).toString(16).padStart(2, '0')).join('')}`;

/**
 * 雲的位置是 [x, y, 寬度的一半, 濃淡]，避開航線。
 * 航線是一段三次貝茲曲線，飛機在 at 的位置，size 是飛機的大小。
 */
const ALONE = {
  height: 190,
  clouds: [[122, 40, 92, 1], [330, 118, 74, 0.8], [560, 116, 60, 0.75]],
  flights: [{ route: [[-8, 146], [150, 146], [250, 38], [612, 26]], at: 0.7, size: 1.35 }],
};
/** 兩條航線從不同的地方來，會合以後一起往前。圖比較矮，手機打開信就看得到按鈕。 */
const TOGETHER = {
  height: 140,
  clouds: [[96, 26, 78, 1], [520, 88, 58, 0.7]],
  flights: [
    { route: [[-8, 104], [170, 104], [250, 38], [612, 24]], at: 0.72, size: 1.3 },
    { route: [[120, 166], [215, 97], [320, 82], [612, 43]], at: 0.45, size: 1.06 },
  ],
};

const lerp = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t);
/** 把曲線從 t 切成兩段，回傳切點、兩段的控制點與切線角度。 */
function split([a, b, c, d], t) {
  const ab = lerp(a, b, t), bc = lerp(b, c, t), cd = lerp(c, d, t);
  const abc = lerp(ab, bc, t), bcd = lerp(bc, cd, t), at = lerp(abc, bcd, t);
  return { at, before: [a, ab, abc, at], after: [at, bcd, cd, d], tilt: Math.atan2(bcd[1] - abc[1], bcd[0] - abc[0]) * 180 / Math.PI };
}
const curve = (points) => { const [a, ...rest] = points.map((p) => p.map((v) => v.toFixed(1)).join(' ')); return `M${a}C${rest.join(' ')}`; };

function drawPlane() {
  const line = plane.lineLight, shade = mix(plane.wing, line, 0.14);
  return `<g stroke="${line}" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round">
    <path d="M10.6 21.8 6.8 14.6H3.6L5.6 24 3.6 33.4H6.8L10.6 26.2Z" fill="${plane.wing}"/>
    <path d="M30 21.2 18.8 4.2H13.8L18.4 21.2Z" fill="${plane.wing}"/><path d="M30 26.8 18.8 43.8H13.8L18.4 26.8Z" fill="${shade}"/>
    <path d="M4.4 24C4.4 21.7 6.2 20.3 8.8 20.3H33.2C39.8 20.3 45.2 22.1 45.2 24S39.8 27.7 33.2 27.7H8.8C6.2 27.7 4.4 26.3 4.4 24Z" fill="${plane.body}"/>
    <path d="M36.2 21.7C37.6 23 37.6 25 36.2 26.3" fill="none" stroke-width="1.9"/>
    <path d="M13 24H29" stroke-width="1.4" stroke-dasharray="0.1 4" opacity=".6" fill="none"/></g>`;
}

function draw(name, { height: HEIGHT, clouds, flights }) {
  const s = sky[name], night = name === 'night', glow = { dawn: 0.16, dusk: 0.8 }[name];
  const mist = night ? s.ridgeNear : mix(plane.body, s.ridgeNear, 0.78);
  const ridges = [['far', 26, s.ridgeFar], ['middle', 58, mix(s.ridgeFar, s.ridgeNear, 0.5)], ['near', 76, s.ridgeNear]];
  const routes = flights.map(({ route, at, size }) => ({ ...split(route, at), size }));
  const ground = `translate(0 ${HEIGHT - RIDGE_HEIGHT * WIDTH / NARROW_ART.width + 40}) scale(${WIDTH / NARROW_ART.width} 1.05)`;
  const stars = STARS.map((p) => ({ ...p, x: p.x * WIDTH, y: 10 + p.y * (HEIGHT - 50) }));
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${WIDTH * SCALE}" height="${HEIGHT * SCALE}" viewBox="0 0 ${WIDTH} ${HEIGHT}">
  <defs>
    <linearGradient id="sky" x1="0" x2="0" y1="0.02" y2="0.86">${s.stops.map(([color, at]) => `<stop offset="${at / 100}" stop-color="${color}"/>`).join('')}</linearGradient>
    <radialGradient id="cloud"><stop offset="0" stop-color="#fff"/><stop offset=".45" stop-color="#fff" stop-opacity=".62"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>
    <radialGradient id="glow"><stop offset="0" stop-color="${plane.wing}" stop-opacity=".5"/><stop offset=".5" stop-color="${plane.wing}" stop-opacity=".16"/><stop offset="1" stop-color="${plane.wing}" stop-opacity="0"/></radialGradient>
    <radialGradient id="star"><stop offset="0" stop-color="#fff" stop-opacity=".42"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>
    ${ridges.map(([id, from, color]) => `<linearGradient id="${id}" x1="0" x2="0" y1="${from}" y2="${from + 38}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="${color}"/><stop offset="1" stop-color="${mist}"/></linearGradient>`).join('')}
  </defs>
  <rect width="${WIDTH}" height="${HEIGHT}" fill="url(#sky)"/>
  ${glow ? `<ellipse cx="${WIDTH * glow}" cy="${HEIGHT - 62}" rx="230" ry="92" fill="url(#glow)"/>` : ''}
  ${night
    ? stars.map((p) => `<g opacity="${p.o.toFixed(2)}">${p.bright ? `<circle cx="${p.x.toFixed(1)}" cy="${p.y.toFixed(1)}" r="${(p.r * 3.4).toFixed(1)}" fill="url(#star)"/>` : ''}<circle cx="${p.x.toFixed(1)}" cy="${p.y.toFixed(1)}" r="${p.r.toFixed(2)}" fill="#fff"/></g>`).join('')
    : clouds.map(([x, y, half, o]) => `<g transform="translate(${x} ${y}) rotate(-4)" opacity="${o}">${CIRRUS.map((c) => `<ellipse cx="${(c.dx * half).toFixed(1)}" cy="${c.dy}" rx="${(c.rx * half).toFixed(1)}" ry="${c.ry}" fill="url(#cloud)" opacity="${(c.o + 0.18).toFixed(2)}"/>`).join('')}</g>`).join('')}
  <g transform="${ground}">
    <path d="${NARROW_ART.far}" fill="url(#far)"/><path d="${NARROW_ART.middle}" fill="url(#middle)"/><path d="${NARROW_ART.near}" fill="url(#near)"/>
  </g>
  ${routes.map((route) => `<path d="${curve(route.after)}" fill="none" stroke="${s.routeSoft}" stroke-width="2" stroke-dasharray="1 7" stroke-linecap="round"/>
  <path d="${curve(route.before)}" fill="none" stroke="${s.route}" stroke-width="2.5" stroke-linecap="round"/>
  <g transform="translate(${route.at.map((v) => v.toFixed(1)).join(' ')}) rotate(${route.tilt.toFixed(1)}) scale(${route.size}) translate(-24 -24)">${drawPlane()}</g>`).join('')}
  <g transform="${ground}"><path d="${NARROW_ART.front}" fill="#ffffff"/></g>
</svg>`;
}

fs.mkdirSync(out, { recursive: true });
const scenes = [...Object.keys(sky.hours).map((name) => [name, name, ALONE]), ['together', 'day', TOGETHER]];
for (const [title, name, scene] of scenes) {
  const file = path.join(out, `${title}.png`);
  await sharp(Buffer.from(draw(name, scene))).png({ compressionLevel: 9, adaptiveFiltering: true }).toFile(file);
  console.log(`${path.relative(root, file)}　${(fs.statSync(file).size / 1024).toFixed(0)} KB`);
}
