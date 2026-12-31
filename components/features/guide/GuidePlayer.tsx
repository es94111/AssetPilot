'use client';

import { Check, Pause, Play, RotateCcw } from 'lucide-react';
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react';
import { useSky } from '@/components/charts/hooks';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { MOTION } from '@/lib/generated/design';
import { compile, compileCard, type Scene, type Timeline, type Track } from '@/lib/guide/stage';
import { canMove } from '@/lib/motion';
import { cuesOf, GuideStage, type StageValues } from './GuideStage';
import styles from './player.module.css';

const REDUCE = '(prefers-reduced-motion: reduce)';
const watchMotion = (changed: () => void) => { const query = matchMedia(REDUCE); query.addEventListener('change', changed); return () => query.removeEventListener('change', changed); };
const useReducedMotion = () => useSyncExternalStore(watchMotion, () => matchMedia(REDUCE).matches, () => true);
const watchClock = (changed: () => void) => { const timer = setInterval(changed, 60_000); return () => clearInterval(timer); };
const hourNow = () => new Date().getHours();

/** 軌道換成瀏覽器的影格。整段一起播，跳到任何一步只要改 currentTime。 */
function frames(track: Track, size: number, total: number, style: (value: number[]) => Keyframe, easing: string): Keyframe[] {
  const list: Keyframe[] = [];
  for (let i = 0; i < track.length; i += size) list.push({ ...style(track.slice(i + 1, i + size)), offset: Math.min(1, track[i] / total), easing });
  list.push({ ...list[list.length - 1], offset: 1 });
  return list;
}

/** 不走 lib/motion.ts 的 play()：這裡要能暫停、跳到任何一步。減少動態效果時不會用到，見 GuidePlayer。 */
function animate(svg: SVGSVGElement, timeline: Timeline): Animation[] {
  const { ease } = MOTION, { total } = timeline, out: Animation[] = [];
  const run = (el: Element, keys: Keyframe[]) => { const animation = el.animate(keys, { duration: total, fill: 'both' }); animation.pause(); out.push(animation); };
  cuesOf(timeline).forEach((cue, i) => {
    const el = svg.querySelector(`[data-cue="${i}"]`);
    if (!el) return;
    if (cue.o) run(el, frames(cue.o, 2, total, ([v]) => ({ opacity: v }), ease));
    if (cue.m) run(el, frames(cue.m, 3, total, ([x, y]) => ({ translate: `${x}px ${y}px` }), ease));
    if (cue.s) run(el, frames(cue.s, 3, total, ([x, y]) => ({ scale: `${x} ${y}` }), ease));
    if (cue.p) run(el, frames(cue.p, 2, total, ([v]) => ({ strokeDashoffset: 1 - v }), 'linear'));
    if (cue.fly) run(el, frames(cue.fly, 4, total, ([x, y, turn]) => ({ translate: `${x}px ${y}px`, rotate: `${turn}deg` }), 'linear'));
  });
  return out;
}

type State = 'playing' | 'paused' | 'ended';

/**
 * 三步的示範。播一次就停，不循環。可以暫停、重播，或直接按某一步。
 * 離開畫面、切到別的分頁會自己停，回來再接著播。減少動態效果時改成每一步一張圖，不會動。
 */
export function GuidePlayer({ scene, steps, auto = true, sky: fixed }: { scene: Scene; steps: readonly string[]; /** 使用者自己打開的課才自動播。 */ auto?: boolean; sky?: string }) {
  const timeline = useMemo(() => compile(scene, steps), [scene, steps]);
  const reduced = useReducedMotion();
  const clockSky = useSky(useSyncExternalStore(watchClock, hourNow, () => 12)), sky = fixed ?? clockSky;
  if (reduced) return (
    <ol className={styles.strip} role="list" data-guide="still">
      {steps.map((step, i) => <li key={step}><GuideStage timeline={timeline} at={timeline.steps[i].still} sky={sky} /><p><b aria-hidden="true">{i + 1}</b>{step}</p></li>)}
    </ol>
  );
  return <Playing key={steps.join()} timeline={timeline} steps={steps} auto={auto} sky={sky} />;
}

function Playing({ timeline, steps, auto, sky }: { timeline: Timeline; steps: readonly string[]; auto: boolean; sky: string }) {
  const { t: say } = useT();
  const svg = useRef<SVGSVGElement>(null), frame = useRef<HTMLDivElement>(null), list = useRef<HTMLOListElement>(null);
  const all = useRef<Animation[]>([]), timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  /** 是使用者想播，還是只是暫時看不到。 */
  const wants = useRef(auto), visible = useRef(false);
  const [state, setState] = useState<State>(auto ? 'playing' : 'paused'), [step, setStep] = useState(0);

  const now = () => Number(all.current[0]?.currentTime ?? 0);
  const follow = useCallback(function next() {
    clearTimeout(timer.current);
    const t = now(), at = timeline.steps.findLastIndex((s) => s.start <= t + 1);
    setStep(Math.max(0, at));
    if (t >= timeline.total - 1) { wants.current = false; setState('ended'); return; }
    // 只在換步的那一刻醒來，中間不跑程式。
    timer.current = setTimeout(next, (timeline.steps[at + 1]?.start ?? timeline.total) - t + 4);
  }, [timeline]);
  const halt = useCallback(() => { clearTimeout(timer.current); for (const a of all.current) a.pause(); }, []);
  const run = useCallback(() => { for (const a of all.current) a.play(); follow(); }, [follow]);
  const seek = useCallback((t: number) => { for (const a of all.current) a.currentTime = t; }, []);
  /** 使用者按了播放。字放大時圖可能在畫面外面，先捲回來；還看不到時不播，捲到了由下面的觀察器接著播。 */
  const play = () => {
    wants.current = true;
    setState('playing');
    if (visible.current) run(); else halt();
    frame.current?.scrollIntoView({ block: 'nearest', behavior: canMove() ? 'smooth' : 'instant' });
  };
  const start = (t: number) => { seek(t); setStep(Math.max(0, timeline.steps.findLastIndex((s) => s.start <= t + 1))); play(); };
  const toggle = () => { if (state === 'ended') start(0); else if (state === 'playing') { wants.current = false; halt(); setState('paused'); } else play(); };

  useLayoutEffect(() => {
    if (!svg.current) return;
    const { total } = timeline;
    all.current = animate(svg.current, timeline);
    // 每一步下面的進度，和圖用同一個時鐘。
    list.current?.querySelectorAll('[data-meter]').forEach((el, i) => {
      const { start: from, still } = timeline.steps[i], meter = el.animate([{ scale: '0 1', offset: 0 }, { scale: '0 1', offset: from / total }, { scale: '1 1', offset: still / total }, { scale: '1 1', offset: 1 }], { duration: total, fill: 'both' });
      meter.pause(); all.current.push(meter);
    });
    const running = all.current;
    return () => { clearTimeout(timer.current); for (const a of running) a.cancel(); all.current = []; };
  }, [timeline]);

  useEffect(() => {
    const sync = () => { if (!wants.current) return; if (visible.current && !document.hidden) run(); else halt(); };
    const watch = new IntersectionObserver(([entry]) => { visible.current = entry.intersectionRatio >= 0.35; sync(); }, { threshold: [0, 0.35] });
    watch.observe(frame.current!);
    document.addEventListener('visibilitychange', sync);
    return () => { watch.disconnect(); document.removeEventListener('visibilitychange', sync); halt(); };
  }, [run, halt]);

  const [Icon, words] = state === 'playing' ? [Pause, 'ui.guide.pause'] as const : state === 'ended' ? [RotateCcw, 'ui.guide.replay'] as const : [Play, 'ui.guide.play'] as const;
  return (
    <div className={styles.player} data-guide={state}><div className={styles.layout}>
      <div>
        <div ref={frame} className={styles.frame}><GuideStage ref={svg} timeline={timeline} sky={sky} /></div>
        {/* 控制放在圖外面，才不會蓋住示範的按鈕。文字跟著狀態換，不用 aria-pressed。 */}
        <div className={styles.controls}>
          <Button type="button" variant="secondary" size="sm" onClick={toggle}><Icon aria-hidden />{say(words)}</Button>
          <span>{say('ui.guide.example')}</span>
        </div>
      </div>
      <ol ref={list} className={styles.steps} role="list">
        {steps.map((text, i) => (
          <li key={text}>
            <button type="button" aria-current={i === step ? 'step' : undefined} data-done={i < step || state === 'ended' || undefined} onClick={() => start(timeline.steps[i].start)}>
              <span className={styles.node} aria-hidden="true">{i < step || state === 'ended' ? <Check /> : i + 1}</span>
              <span className={styles.words}>{text}<i className={styles.meter} aria-hidden="true"><i data-meter="" /></i></span>
            </button>
          </li>
        ))}
      </ol>
    </div></div>
  );
}

/**
 * 首頁引導卡的小圖：出現時播一次就停在最後，不到五秒，所以不需要暫停鍵。
 * done 是做這件事以前已經完成幾件。values 填使用者自己的金額與名稱，不可以放示範值。still 是不播，直接停在最後。
 */
export function GuideCardArt({ scene, done = 0, values, still = false, sky: fixed }: { scene: Scene; done?: number; values?: StageValues; still?: boolean; sky?: string }) {
  const svg = useRef<SVGSVGElement>(null), timeline = useMemo(() => compileCard(scene, done), [scene, done]), reduced = useReducedMotion();
  const clockSky = useSky(useSyncExternalStore(watchClock, hourNow, () => 12));
  useLayoutEffect(() => {
    if (reduced || still || !svg.current) return;
    const all = animate(svg.current, timeline);
    for (const animation of all) animation.play();
    return () => { for (const animation of all) animation.cancel(); };
  }, [timeline, reduced, still]);
  return <GuideStage ref={svg} timeline={timeline} at={reduced || still ? timeline.total : 0} values={values} sky={fixed ?? clockSky} />;
}
