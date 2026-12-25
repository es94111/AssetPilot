import { linePath, runs, scale, type Gap } from '@/lib/chartScale';
import styles from './charts.module.css';

export interface SparkProps {
  /** 由舊到新。null 是沒有資料，線會斷開。 */
  values: readonly (number | null)[];
  width?: number;
  height?: number;
  /** 給報讀軟體的一句話，例如「近 30 天上漲 3.2%」。旁邊已經有同樣的文字就不用給，圖會略過不唸。 */
  label?: string;
  /** 線的顏色，預設次文字色。漲跌請用 var(--up)、var(--down)，旁邊要有 ▲▼。 */
  color?: string;
}

/** 清單裡的小走勢線。沒有座標、不能拖曳，只看方向；數字寫在旁邊。 */
export function Spark({ values, width = 72, height = 32, label, color = 'var(--text2)' }: SparkProps) {
  const known = values.filter((v): v is number => typeof v === 'number');
  const x = scale(0, Math.max(1, values.length - 1), 2, width - 5), y = scale(Math.min(...known), Math.max(...known), height - 4, 4);
  const points = values.map((v, i): Gap => (typeof v === 'number' ? [x(i), y(v)] : null));
  const end = runs(points).at(-1)?.at(-1);
  return (
    <svg width={width} height={height} className={styles.spark} role={label ? 'img' : undefined} aria-label={label} aria-hidden={label ? undefined : true}>
      {known.length < 2 && <line x1="2" x2={width - 5} y1={height / 2} y2={height / 2} stroke="var(--line-strong)" strokeDasharray="2 4" />}
      <path d={linePath(points)} fill="none" stroke={color} strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round" />
      {end && known.length > 1 && <circle cx={end[0]} cy={end[1]} r="2.5" fill={color} />}
    </svg>
  );
}
