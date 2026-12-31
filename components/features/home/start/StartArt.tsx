'use client';

import { useEffect, useState, type ComponentProps, type ComponentType } from 'react';
import type CardArt from './CardArt';
import styles from './start.module.css';
// 樣式不能跟著延後載入，原因見 LazyTransactionForm.tsx。
import '@/components/features/guide/player.module.css';
import '@/components/features/guide/stage.module.css';

type Props = ComponentProps<typeof CardArt>;

/** 載入過就留著，之後換頁回來馬上就有。 */
let loaded: ComponentType<Props> | null = null;

/** 只有新手和很久沒來的人看得到，所以另外下載，先留好位置。載不到就只是沒有圖，卡片照樣能用。 */
export function StartArt(props: Props) {
  const [Art, setArt] = useState(() => loaded);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    if (Art) return;
    let gone = false;
    import('./CardArt').then(({ default: art }) => { loaded = art; if (!gone) setArt(() => art); }, () => { if (!gone) setFailed(true); });
    return () => { gone = true; };
  }, [Art]);
  if (failed) return null;
  return <div className={styles.art} data-start-art={props.film}>{Art && <Art key={`${props.film}-${props.done}`} {...props} />}</div>;
}
