'use client';

import { ArrowDown, ArrowUp, ArrowUpToLine, GripVertical } from 'lucide-react';
import { useEffect, useRef, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { ListMotion } from '@/components/ui/ListMotion';
import { Switch } from '@/components/ui/Switch';
import {
  DEFAULT_HOME_LAYOUT, HOME_PRESETS, moveModule, presetOf, sameLayout, toggleModule, type HomeLayout, type HomeModule, type HomePreset,
} from '@/lib/dashboardPreferences';
import styles from './home.module.css';
import { useDragOrder } from './useDragOrder';

export const moduleName = (id: HomeModule) => `ui.home.${id}.title`;

/** 編輯時出現在模組上面的一塊：三種組合、恢復預設、完成。 */
export function EditBar({ layout, onChange, onDone }: { layout: HomeLayout; onChange: (next: HomeLayout) => void; onDone: () => void }) {
  const { t } = useT();
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => { title.current?.focus({ preventScroll: true }); }, []);
  const current = presetOf(layout);
  return (
    <section aria-labelledby="home-edit" className={styles.editBar}>
      <div className="flex items-center justify-between gap-3">
        <h2 ref={title} id="home-edit" tabIndex={-1} className="type-section outline-none">{t('ui.home.edit.title')}</h2>
        <Button type="button" onClick={onDone}>{t('ui.home.edit.done')}</Button>
      </div>
      <p className="type-sub mt-1 text-text2">{t('ui.home.edit.hint')}</p>
      <div className="mt-3 flex flex-wrap items-center gap-2">
        {(Object.keys(HOME_PRESETS) as HomePreset[]).map((name) => (
          <Button key={name} type="button" variant={current === name ? 'secondary' : 'outline'} aria-pressed={current === name} onClick={() => onChange(HOME_PRESETS[name])}>{t(`ui.home.preset.${name}`)}</Button>
        ))}
        <Button type="button" variant="ghost" disabled={sameLayout(layout, DEFAULT_HOME_LAYOUT)} onClick={() => onChange(DEFAULT_HOME_LAYOUT)}>{t('ui.home.edit.reset')}</Button>
      </div>
    </section>
  );
}

/** 編輯中的一疊。每張卡片留在原本的位置，只露出上半部，好拖也看得出是哪一塊。 */
export function EditStack({ modules, layout, suggested, onChange, render }: {
  modules: HomeModule[];
  layout: HomeLayout;
  /** 還關著、但這個人應該用得到的那一塊。 */
  suggested?: HomeModule;
  onChange: (next: HomeLayout) => void;
  render: (id: HomeModule) => ReactNode;
}) {
  const { t } = useT();
  const drop = (id: HomeModule, to: number) => onChange(moveModule(layout, modules, id, to));
  const { order, dragging, itemRef, handle } = useDragOrder(modules, drop);
  /** 移動後按鈕可能變成不能按，焦點改放到同一張卡片還能按的那顆。 */
  const move = (id: HomeModule, to: number, from: HTMLElement) => {
    const card = from.closest('li');
    drop(id, to);
    requestAnimationFrame(() => {
      if (document.activeElement === document.body || (document.activeElement as HTMLButtonElement | null)?.disabled) card?.querySelector<HTMLButtonElement>('button:not(:disabled)')?.focus();
    });
  };
  return (
    // 拖著的那張跟著手指，不能加 data-move，否則會被拉回原位。
    <ListMotion version={order.join()} scope="edit"><ol className={styles.editStack}>
      {order.map((id, at) => {
        const name = t(moduleName(id)), on = !layout.hidden.includes(id);
        return (
          <li key={id} ref={itemRef(id)} data-move={dragging === id ? undefined : id} data-home-edit={id} data-dragging={dragging === id || undefined} className={styles.editItem}>
            <div className="flex flex-wrap items-center gap-x-1 px-2 py-1">
              <span {...handle(id)} title={t('ui.home.edit.drag')} aria-hidden="true" className={styles.grip}><GripVertical className="size-5" /></span>
              <Switch
                label={t(moduleName(id))}
                checked={on} onChange={(next) => onChange(toggleModule(layout, id, next))}
                className="min-w-0 flex-1 basis-[8rem] flex-row-reverse justify-end gap-3 py-1"
              />
              <span className="ms-auto flex">
                <IconButton label={t('ui.home.edit.top', { name })} icon={<ArrowUpToLine />} disabled={at === 0} onClick={(event) => move(id, 0, event.currentTarget)} />
                <IconButton label={t('ui.home.edit.up', { name })} icon={<ArrowUp />} disabled={at === 0} onClick={(event) => move(id, at - 1, event.currentTarget)} />
                <IconButton label={t('ui.home.edit.down', { name })} icon={<ArrowDown />} disabled={at === order.length - 1} onClick={(event) => move(id, at + 1, event.currentTarget)} />
              </span>
            </div>
            {!on && id === suggested && <p className="type-sub -mt-1 px-4 pb-3 text-text2">{t('ui.home.edit.suggestInvest')}</p>}
            {on && <div className={styles.preview} inert aria-hidden="true">{render(id)}</div>}
          </li>
        );
      })}
    </ol></ListMotion>
  );
}
