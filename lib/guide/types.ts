/** 教學動畫的資料格式。劇本由人寫，時間軸由 stage.ts 排出來。 */

/** [毫秒, 值…] 依序排開。兩點之間用 tokens.json 的 ease，值相同就是停著。 */
export type Track = number[];

interface Motion {
  /** 透明度 [t, 0～1] */
  o?: Track;
  /** 位移 [t, x, y] */
  m?: Track;
  /** 縮放 [t, x, y]，中心是 at */
  s?: Track;
  at?: [number, number];
}

/** 畫面只由五種東西組成，所以每個平台的畫法都很短。座標的單位是舞台的格子。 */
export type Part = Motion & (
  | { k: 'g'; parts: Part[] }
  | { k: 'box'; x: number; y: number; w: number; h: number; r: number; fill?: string; line?: string }
  /** y 是文字的基線。t 是 {名稱} 時由播放器填上使用者自己的內容，放不下就截到 max。 */
  | { k: 'text'; x: number; y: number; t: string; size: number; bold: number; tone: string; end?: 'middle' | 'end'; max?: number }
  | { k: 'icon'; x: number; y: number; size: number; name: string; tone: string }
  /** pts 是 [x, y, x, y…]，p 是畫到哪裡 [t, 0～1] */
  | { k: 'path'; pts: number[]; tone: string; width: number; dots?: boolean; p?: Track }
);

export interface Stop {
  x: number;
  y: number;
  /** 圈裡的字。沒有就是空心圈，走過後打勾。 */
  n?: string;
  /** 圈下面的字，也可以是 {名稱} */
  label?: string;
  /** 還沒到的空心圈，透明度 */
  ahead: Track;
  /** 走過的實心圈，透明度 */
  past: Track;
}

export interface Flight {
  /** 飛機 [t, x, y, 角度]。點排得很密，點和點之間走直線。 */
  at: Track;
  /** 整條路線，畫成點線 */
  pts: number[];
  /** 飛過的實線。中斷過的航線有兩段。 */
  trails: { pts: number[]; p: Track }[];
  stops: Stop[];
  /** 飛機後面的信，透明度 */
  mail?: Track;
}

/** 排好的一段動畫。網頁在瀏覽器裡排，App 讀 tools/generate-app-content.mjs 產生的檔案。 */
export interface Timeline {
  /** 寬固定 320 */
  height: number;
  /** 白紙的上緣與高 */
  paper: { y: number; h: number };
  total: number;
  /** 每一步從哪裡開始，以及不播動畫時要停在哪一刻 */
  steps: { start: number; still: number }[];
  parts: Part[];
  flight: Flight;
}

/** 一個積木，用哪個欄位就是哪一種，見 blocks.ts。id 是動作用來指它的名字。 */
export type Item = {
  id?: string;
  /** 和上一個放在同一格，用來演「換掉」 */
  over?: boolean;
} & Record<string, unknown>;

export interface Scene {
  /** 課程的每個畫面都有標題，寫真的畫面叫什麼。引導卡沒有。 */
  views: { title?: string; items: Item[] }[];
  /** 每一步依序做的動作，例如 "tap save"，見 stage.ts 的 verbs。 */
  steps: string[][];
  /** 飛往第幾步的途中帶著一封信（從 0 算）。0 是一開場就帶著。 */
  mail?: number;
  /** 只有引導卡要寫：list 是起步清單，cruise 是直接飛進來，gap 是中斷過的航線。 */
  flight?: 'list' | 'cruise' | { gap: [string, string] };
  /** 起步清單還沒完成任何一件，飛機留在跑道 */
  stay?: boolean;
}
