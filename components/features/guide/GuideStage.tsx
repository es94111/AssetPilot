'use client';

import {
  ArrowDownUp, ArrowLeftRight, Banknote, Bell, BookOpen, Building2, ChevronDown, CalendarDays, Camera, ChartLine, ChartPie, Check, CircleCheck, CircleX, Clock, Coffee, CookingPot, Copy, CreditCard, Database, Download, Ellipsis, Eye, FileArchive, FileSpreadsheet, FileText, Fingerprint, Flag, Gift, Globe, GraduationCap, House, HousePlus, Image as Picture, KeyRound, Landmark, LayoutGrid, Link as Chain, Lock, Mail, MailCheck, MapPin, Moon, Package, Pencil, Phone, PiggyBank, Plane as Trip, Plus, Receipt, ReceiptText, RefreshCw, Send, Settings, ShieldCheck, ShoppingBasket, Smartphone, Soup, Sparkles, Store, Tag, TrainFront, TriangleAlert, User, UserPlus, Users, Utensils, Wallet, WifiOff, Wifi, Workflow, Zap, Monitor, LogOut, Hourglass, ListChecks, Server, Apple, Search, Star, ChevronLeft, ChevronRight, EyeOff, SlidersHorizontal, MessageCircle, History, Upload,
} from 'lucide-react';
import { useMemo, type ComponentType, type CSSProperties, type ReactNode, type Ref, type SVGProps } from 'react';
import { Plane } from '@/components/charts/Plane';
import { EntrySky } from '@/components/public/EntrySky';
import { fillIn } from '@/lib/guide/draft';
import { STAGE, type Part, type Timeline, type Track } from '@/lib/guide/stage';
import styles from './stage.module.css';

/** 劇本用到的圖示。少了哪一個，測試會列出來。 */
export const STAGE_ICONS: Record<string, ComponentType<SVGProps<SVGSVGElement>>> = {
  'arrow-down-up': ArrowDownUp, 'arrow-left-right': ArrowLeftRight, banknote: Banknote, bell: Bell, 'book-open': BookOpen, 'building-2': Building2, 'chevron-down': ChevronDown, 'calendar-days': CalendarDays, camera: Camera, 'chart-line': ChartLine, 'chart-pie': ChartPie, check: Check, 'circle-check': CircleCheck, 'circle-x': CircleX, clock: Clock, coffee: Coffee, 'cooking-pot': CookingPot, copy: Copy, 'credit-card': CreditCard, database: Database, download: Download, ellipsis: Ellipsis, eye: Eye, 'file-archive': FileArchive, 'file-spreadsheet': FileSpreadsheet, 'file-text': FileText, fingerprint: Fingerprint, flag: Flag, gift: Gift, globe: Globe, 'graduation-cap': GraduationCap, house: House, 'house-plus': HousePlus, image: Picture, 'key-round': KeyRound, landmark: Landmark, 'layout-grid': LayoutGrid, link: Chain, lock: Lock, mail: Mail, 'mail-check': MailCheck, 'map-pin': MapPin, moon: Moon, package: Package, pencil: Pencil, phone: Phone, 'piggy-bank': PiggyBank, plane: Trip, plus: Plus, receipt: Receipt, 'receipt-text': ReceiptText, 'refresh-cw': RefreshCw, send: Send, settings: Settings, 'shield-check': ShieldCheck, 'shopping-basket': ShoppingBasket, smartphone: Smartphone, soup: Soup, sparkles: Sparkles, store: Store, tag: Tag, 'train-front': TrainFront, 'triangle-alert': TriangleAlert, user: User, 'user-plus': UserPlus, users: Users, utensils: Utensils, wallet: Wallet, 'wifi-off': WifiOff, wifi: Wifi, workflow: Workflow, zap: Zap, monitor: Monitor, 'log-out': LogOut, hourglass: Hourglass, 'list-checks': ListChecks, server: Server, apple: Apple, search: Search, star: Star, upload: Upload, history: History, 'message-circle': MessageCircle, 'sliders-horizontal': SlidersHorizontal, 'eye-off': EyeOff, 'chevron-right': ChevronRight, 'chevron-left': ChevronLeft,
};

/** 停著的時候只要最後一個到過的值，不必算曲線：劇本保證每一步的結尾都是靜止的。 */
function rest(track: Track, size: number, t: number): number[] {
  let at = 0;
  for (let i = 0; i < track.length; i += size) if (track[i] <= t) at = i;
  return track.slice(at + 1, at + size);
}

const kebab = (name: string) => name.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`);
/** 顏色都來自 tokens.json。「cat1/14」是 14% 的顏色疊在卡片上。 */
function paint(tone: string) {
  const [name, share] = tone.split('/');
  return share ? `color-mix(in srgb, var(--${kebab(name)}) ${share}%, ${name === 'accent' ? 'transparent' : 'var(--surface)'})` : `var(--${kebab(name)})`;
}

/** 每個會動的元件和它的動作。播放器依 data-cue 找到元件，順序相同。 */
export type Cues = { o?: Track; m?: Track; s?: Track; p?: Track; fly?: Track }[];

/** 引導卡裡 {名稱} 要填的字，例如 { was: '−120', now: '19,880' }。金額由頁面排好，才會跟著「隱藏金額」。 */
export type StageValues = Record<string, string>;
const NO_VALUES: StageValues = {};

function draw(timeline: Timeline, at: number, values: StageValues) {
  const cues: Cues = [];
  const cue = (motion: Cues[number]) => cues.push(motion) - 1;
  const still = ({ o, m, s, at: center }: { o?: Track; m?: Track; s?: Track; at?: [number, number] }): CSSProperties => ({
    ...(o && { opacity: rest(o, 2, at)[0] }),
    ...(m && { translate: rest(m, 3, at).map((n) => `${n}px`).join(' ') }),
    ...(s && { scale: rest(s, 3, at).join(' '), transformOrigin: `${center![0]}px ${center![1]}px` }),
  });
  const node = (part: Part, key: number): ReactNode => {
    const moves = part.o || part.m || part.s, common = { key, style: moves ? still(part) : undefined, 'data-cue': moves ? cue({ o: part.o, m: part.m, s: part.s }) : undefined };
    switch (part.k) {
      case 'g': return <g {...common}>{part.parts.map(node)}</g>;
      case 'box': return <rect {...common} x={part.x} y={part.y} width={part.w} height={part.h} rx={part.r} fill={part.fill ? paint(part.fill) : 'none'} stroke={part.line && paint(part.line)} />;
      case 'text': return <text {...common} x={part.x} y={part.y} fontSize={part.size} fontWeight={part.bold} fill={paint(part.tone)} textAnchor={part.end}>{fillIn(part.t, values, part.size, part.max)}</text>;
      case 'icon': { const Icon = STAGE_ICONS[part.name]; return Icon ? <g {...common}><Icon x={part.x} y={part.y} width={part.size} height={part.size} color={paint(part.tone)} strokeWidth={1.9} /></g> : null; }
      case 'path': return <polyline {...common} data-cue={part.p ? cue({ p: part.p }) : undefined} points={part.pts.join(' ')} pathLength={part.dots ? undefined : 1} className={part.dots ? styles.dots : styles.trace} stroke={paint(part.tone)} strokeWidth={part.width} style={part.dots ? undefined : { strokeDashoffset: 1 - (part.p ? rest(part.p, 2, at)[0] : 1) }} />;
    }
  };
  const { flight, paper } = timeline, [x, y, turn] = rest(flight.at, 4, at);
  const tree = <>
    <polyline points={flight.pts.join(' ')} className={styles.ahead} />
    {flight.trails.map((trail, i) => <polyline key={i} points={trail.pts.join(' ')} pathLength={1} className={styles.flown} data-cue={cue({ p: trail.p })} style={{ strokeDashoffset: 1 - rest(trail.p, 2, at)[0] }} />)}
    {flight.stops.map((stop, i) => ([['ahead', stop.ahead], ['past', stop.past]] as const).map(([name, o]) => (
      <g key={name + i} className={styles.stop} data-past={name === 'past' || undefined} data-cue={cue({ o })} style={{ opacity: rest(o, 2, at)[0] }}>
        <circle cx={stop.x} cy={stop.y} r={8.5} />
        {stop.n ? <text x={stop.x} y={stop.y + 4}>{stop.n}</text> : name === 'past' && <path d={`M${stop.x - 3.6} ${stop.y + 0.3}l2.6 2.6 4.8 -5.4`} />}
      </g>
    )))}
    {flight.stops.map((stop, i) => stop.label && <text key={i} x={stop.x} y={stop.y + 19} className={styles.label}>{fillIn(stop.label, values, 12)}</text>)}
    <g data-cue={cue({ fly: flight.at })} style={{ translate: `${x}px ${y}px`, rotate: `${turn}deg` }}>
      {flight.mail && <g data-cue={cue({ o: flight.mail })} style={{ opacity: rest(flight.mail, 2, at)[0] }} className={styles.mail}><path d="M-15 1C-20 5-22 7-24 8" /><rect x={-40} y={3} width={17} height={12} rx={2.5} /><path d="M-39 5 L-31.5 10 L-24 5" /></g>}
      <g transform="scale(.6) translate(-24 -24)"><Plane /></g>
    </g>
    <rect className={styles.paper} x={16} y={paper.y} width={288} height={paper.h} rx={16} />
    <g>{timeline.parts.map(node)}</g>
  </>;
  return { tree, cues };
}

/** 播放器要動的元件，順序和畫出來的 data-cue 相同。 */
export const cuesOf = (timeline: Timeline) => draw(timeline, 0, NO_VALUES).cues;

/**
 * 舞台：只畫 timeline 在 at 這一刻的樣子，本身不會動。播放在 GuidePlayer。
 * 對報讀軟體隱藏，同樣的內容寫在旁邊的步驟文字裡。
 */
export function GuideStage({ timeline, at = 0, sky, values = NO_VALUES, ref }: {
  timeline: Timeline; /** 靜態畫面要停在哪一刻（毫秒）。 */ at?: number; sky: string; values?: StageValues; ref?: Ref<SVGSVGElement>;
}) {
  const tree = useMemo(() => draw(timeline, at, values).tree, [timeline, at, values]);
  return (
    <div aria-hidden="true" className={styles.stage} data-sky={sky} data-stage="" style={{ aspectRatio: `${STAGE.width} / ${timeline.height}` }}>
      <EntrySky />
      <svg ref={ref} viewBox={`0 0 ${STAGE.width} ${timeline.height}`} className={styles.scene}>{tree}</svg>
    </div>
  );
}
