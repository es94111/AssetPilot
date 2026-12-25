'use client';

import { createContext, memo, useCallback, useContext, useId, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { overlaps, type Box } from '@/lib/chartScale';
import { CIRRUS, NARROW_ART, placeClouds, RIDGE_HEIGHT, STARS, WIDE_ART } from '@/lib/skyArt';
import { useSky } from './hooks';
import styles from './sky.module.css';

/** 主視覺的內容告訴天空自己到哪裡為止，天空才知道要畫多高、哪些地方不能有星星。 */
const Stage = createContext<((content: HTMLElement) => () => void) | null>(null);
export const useStage = () => useContext(Stage);

interface Picture { width: number; height: number; quiet: Box[]; calm: Box | null }
const EMPTY: Picture = { width: 0, height: 0, quiet: [], calm: null };
const PictureContext = createContext<Picture>(EMPTY);

/** 山稜線在航線下方還要再往下延伸多少（px）。 */
const TAIL = 56;

/**
 * 天空和主視覺不在同一層時用，例如首頁：天空要放進 `<PageHeader backdrop>` 才能鋪到頂欄後面。
 * 外面包 SkyProvider，`backdrop` 放 <SkyBackdrop>，SkyHero 照常使用。
 */
export function SkyProvider({ children }: { children: ReactNode }) {
  const [picture, setPicture] = useState(EMPTY);
  const register = useCallback((content: HTMLElement) => {
    // 子元件的 layout effect 比父層的 ref 早執行，所以直接往上找。外框的 data-sky 要晚一點才會出現，用 class 找。
    const el = content.closest<HTMLElement>('[data-sky], .shell-col');
    if (!el) return () => {};
    const measure = () => {
      const frame = el.getBoundingClientRect(), body = content.getBoundingClientRect();
      const box = (node: Element, dx: number, dy: number): Box => {
        const r = node.getBoundingClientRect();
        return { x: Math.round(r.left - frame.left) - dx, y: Math.round(r.top - frame.top) - dy, w: Math.round(r.width) + dx * 2, h: Math.round(r.height) + dy * 2 };
      };
      const flight = content.querySelector('[data-flight]');
      const next: Picture = {
        width: Math.round(frame.width), height: Math.round(body.bottom - frame.top + TAIL),
        quiet: [...el.querySelectorAll('[data-quiet], [data-flight] text')].map((node) => box(node, 8, 6)), calm: flight && box(flight, 0, 0),
      };
      setPicture((old) => (JSON.stringify(old) === JSON.stringify(next) ? old : next));
    };
    measure();
    const watch = new ResizeObserver(measure);
    watch.observe(el);
    watch.observe(content);
    // 切換月份時文字會變，大小不一定變。
    const text = new MutationObserver(measure);
    text.observe(content, { childList: true, characterData: true, subtree: true });
    return () => { watch.disconnect(); text.disconnect(); };
  }, []);
  return <Stage value={register}><PictureContext value={picture}>{children}</PictureContext></Stage>;
}

/** 天空、雲、星星與山。高度跟著 SkyHero，寬度跟著最近的 data-sky。 */
export function SkyBackdrop({ hour, flow = true }: { hour: number; /** 撐開外層的高度。放進 PageHeader 的 backdrop 時要開。 */ flow?: boolean }) {
  const sky = useSky(hour);
  const { width, height, quiet, calm } = useContext(PictureContext);
  return <Backdrop flow={flow} night={sky === 'night'} glow={sky === 'dawn' ? 0.16 : sky === 'dusk' ? 0.8 : null} width={width} height={height} quiet={quiet} calm={calm} />;
}

export interface SkyStageProps {
  /** 帳本時區現在幾點，可以有小數。用 /api/home 的 hour。 */
  hour: number;
  children: ReactNode;
  className?: string;
}

/**
 * 整片天空。包住 SkyHero 和旁邊的卡片，天空鋪在它們後面，高度跟著 SkyHero 走。
 * 裡面的文字用 var(--sky-text)、var(--sky-text2)。
 */
export function SkyStage({ hour, children, className }: SkyStageProps) {
  const sky = useSky(hour);
  return (
    <SkyProvider>
      <div className={`${styles.stage} ${className ?? ''}`} data-sky={sky}>
        <SkyBackdrop hour={hour} flow={false} />
        {children}
      </div>
    </SkyProvider>
  );
}

const MIDDLE = 'color-mix(in srgb, var(--ridge-far), var(--ridge-near))';

interface BackdropProps { flow: boolean; night: boolean; glow: number | null; width: number; height: number; quiet: Box[]; calm: Box | null }

const Backdrop = memo(function Backdrop({ flow, night, glow, width, height, quiet, calm }: BackdropProps) {
  const id = useId();
  const wide = width >= 600, art = wide ? WIDE_ART : NARROW_ART;
  const stars = useMemo(() => {
    if (!night || !width) return [];
    // 寬畫面放全部，手機少一點，密度看起來才一樣。
    return STARS.slice(0, Math.min(STARS.length, Math.round((width * height) / 4200))).flatMap((star) => {
      const s = { ...star, x: star.x * width, y: star.y * height }, at: Box = { x: s.x, y: s.y, w: 0, h: 0 };
      if (quiet.some((box) => overlaps(box, at))) return [];
      // 航線附近只留小而淡的星星，不會被看成資料點。
      return calm && overlaps(calm, at) ? (s.r > 0.9 ? [] : [{ ...s, o: s.o * 0.7, bright: false }]) : [s];
    });
  }, [night, width, height, quiet, calm]);
  const clouds = useMemo(() => (night || !width ? [] : placeClouds(width, quiet, calm ? calm.y + (width >= 600 ? calm.h * 0.3 : 0) : height - 170)), [night, width, height, quiet, calm]);
  if (!width || !height) return <div className={`${styles.sky} ${styles.first}`} data-flow={flow || undefined} aria-hidden="true"><svg className={styles.edge} viewBox="0 0 1600 56" preserveAspectRatio="none"><path className={styles.front} d="M0 30C220 14 420 40 700 27S1300 20 1600 32V56H0Z" /></svg></div>;
  return (
    <div className={styles.sky} data-flow={flow || undefined} aria-hidden="true" style={{ height }}>
      <svg width={width} height={height} className={styles.veil}>
        <defs>
          <radialGradient id={`${id}cloud`}><stop offset="0" stopColor="white" /><stop offset=".45" stopColor="white" stopOpacity=".62" /><stop offset="1" stopColor="white" stopOpacity="0" /></radialGradient>
          <radialGradient id={`${id}glow`}><stop offset="0" stopColor="var(--plane-wing)" stopOpacity=".5" /><stop offset=".5" stopColor="var(--plane-wing)" stopOpacity=".16" /><stop offset="1" stopColor="var(--plane-wing)" stopOpacity="0" /></radialGradient>
          <radialGradient id={`${id}star`}><stop offset="0" stopColor="white" stopOpacity=".42" /><stop offset="1" stopColor="white" stopOpacity="0" /></radialGradient>
        </defs>
        {/* 日出在左、日落在右，光從山後面透出來。 */}
        {glow !== null && <ellipse cx={width * glow} cy={height - 78} rx={Math.max(220, width * 0.34)} ry={height * 0.34} fill={`url(#${id}glow)`} />}
        {night
          ? stars.map((s, i) => (
            <g key={i} opacity={s.o.toFixed(2)}>
              {s.bright && <circle cx={s.x} cy={s.y} r={s.r * 3.4} fill={`url(#${id}star)`} />}
              <circle cx={s.x} cy={s.y} r={s.r} fill="white" />
            </g>
          ))
          : clouds.map(({ x: cx, y: cy, half }, i) => (
            <g key={i} transform={`translate(${cx} ${cy}) rotate(-4)`} opacity={i === 2 ? 0.7 : 1}>
              {CIRRUS.map((c, k) => <ellipse key={k} cx={c.dx * half} cy={c.dy} rx={c.rx * half} ry={c.ry} fill={`url(#${id}cloud)`} opacity={c.o + 0.18} />)}
            </g>
          ))}
      </svg>
      <svg className={styles.ridges} viewBox={`0 0 ${art.width} ${RIDGE_HEIGHT}`} preserveAspectRatio="xMidYMax slice" style={{ height: Math.max(RIDGE_HEIGHT, (width / art.width) * RIDGE_HEIGHT) }}>
        <defs>
          {/* 遠的淡、近的深；每一層的山腳都有薄霧，前一層的稜線才看得出來。 */}
          {([['far', 26, 'var(--ridge-far)'], ['middle', 58, MIDDLE], ['near', 76, 'var(--ridge-near)']] as const).map(([name, from, color]) => (
            <linearGradient key={name} id={`${id}${name}`} x1="0" x2="0" y1={from} y2={from + 38} gradientUnits="userSpaceOnUse">
              <stop offset="0" stopColor={color} /><stop offset="1" stopColor="var(--mist)" />
            </linearGradient>
          ))}
        </defs>
        <path d={art.far} fill={`url(#${id}far)`} />
        <path d={art.middle} fill={`url(#${id}middle)`} />
        <path d={art.near} fill={`url(#${id}near)`} />
        <path d={art.front} className={styles.front} />
      </svg>
    </div>
  );
});

/** 讓 SkyHero 在 SkyStage 裡登記自己的位置。 */
export function useStageContent() {
  const register = useStage();
  const ref = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => (ref.current && register ? register(ref.current) : undefined), [register]);
  return ref;
}
