'use client';

import { Component, createRef, type ReactNode } from 'react';
import { freshOf, movesOf, type Place } from '@/lib/listMotion';
import { glow, play } from '@/lib/motion';

/** 載入這麼多筆以後就不滑了，只標新的。慢的手機量一千列要十幾毫秒，會掉格。 */
const MOST_ROWS = 500;

export interface ListMotionProps {
  /** 內容是第幾版。變了才量、才動，例如 useTransactionList 的 revision；載入更多時不變，就不會動。 */
  version: string | number;
  /** 目前看的是哪一份：月份、篩選、排序。換成別份時直接換，不動。 */
  scope: string;
  children: ReactNode;
  className?: string;
}

/**
 * 清單多一筆、少一筆、移動順序時，其他列從原本的位置滑過去，剛記的和剛改的那一列亮一下。
 * 第一次出現、載入更多、換條件都不動。列加 data-move={id}，一天一張的卡片也加；data-version 放 updatedAt。
 */
export class ListMotion extends Component<ListMotionProps> {
  private box = createRef<HTMLDivElement>();
  private running: Animation[] = [];

  // 要在 React 改畫面之前量舊的位置，函式元件沒有對應的寫法。
  getSnapshotBeforeUpdate(before: ListMotionProps) {
    return before.scope === this.props.scope && before.version !== this.props.version ? this.read().places : null;
  }

  componentDidUpdate(_before: ListMotionProps, _state: unknown, before: Map<string, Place> | null) {
    if (!before?.size) return;
    // 上一次還沒滑完：before 記的是滑到一半的位置，先停掉再量新的，才會從那裡接著滑。
    for (const animation of this.running) animation.cancel();
    const { rows, places } = this.read();
    this.running = [...movesOf(before, places, window.innerHeight)].flatMap(([id, by]) => play(rows.get(id), [{ transform: `translateY(${by}px)` }, { transform: 'none' }], { id: 'move' }) ?? []);
    for (const id of freshOf(before, places)) glow(rows.get(id)!);
  }

  private read() {
    const rows = new Map<string, HTMLElement>(), places = new Map<string, Place>();
    const list = [...(this.box.current?.querySelectorAll<HTMLElement>('[data-move]') ?? [])];
    for (const row of list) {
      const { move = '', version } = row.dataset, { top, height } = list.length > MOST_ROWS ? { top: NaN, height: 0 } : row.getBoundingClientRect();
      rows.set(move, row);
      places.set(move, { top, height, group: row.parentElement?.closest<HTMLElement>('[data-move]')?.dataset.move ?? '', version: Number(version) });
    }
    return { rows, places };
  }

  render() {
    return <div ref={this.box} className={this.props.className}>{this.props.children}</div>;
  }
}
