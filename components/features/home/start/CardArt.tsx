import { GuideCardArt } from '@/components/features/guide/GuidePlayer';
import type { StageValues } from '@/components/features/guide/GuideStage';
import type { Scene } from '@/lib/guide/stage';
import cards from '@/shared/guide/cards.json';
import type { Film } from './model';

const scenes = cards as unknown as Record<Film, Scene>;

/** 引導卡的小圖。排版和播放的程式不小，頁面要用 StartArt.tsx，不要直接匯入這一支。 */
export default function CardArt({ film, done, values, still }: { film: Film; done: number; values: StageValues; still: boolean }) {
  return <GuideCardArt scene={scenes[film]} done={done} values={values} still={still} />;
}
