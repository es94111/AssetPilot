'use client';

import { ChevronRight } from 'lucide-react';
import type { ComponentPropsWithoutRef, ReactNode } from 'react';
import { Card, CardHeader } from '@/components/ui/Card';
import { Row } from '@/components/ui/Row';
import { Switch } from '@/components/ui/Switch';
import { cn } from '@/lib/utils';

const EDGE = 'px-4 tablet:px-5 desktop:px-6';

const WIDE = {
  start: 'desktop:@min-[52rem]:grid-cols-[minmax(0,749fr)_minmax(0,363fr)]',
  end: 'desktop:@min-[52rem]:grid-cols-[minmax(0,363fr)_minmax(0,749fr)]',
  both: 'desktop:@min-[52rem]:grid-cols-2',
};

/** 電腦上一寬一窄的兩欄，預設左邊寬。字級放大到兩欄放不下時改成一欄。 */
export function Columns({ wide = 'start', className, children, ...props }: ComponentPropsWithoutRef<'div'> & { wide?: 'start' | 'end' | 'both' }) {
  return (
    <div className={cn('@container min-w-0', className)} {...props}>
      <div className={cn('grid min-w-0 grid-cols-[minmax(0,1fr)] content-start gap-x-6 gap-y-3 tablet:gap-y-4 desktop:pt-2', WIDE[wide])}>{children}</div>
    </div>
  );
}

/** 設定的一組：標題、一句說明、幾列。children 放 <li>，foot 是清單下面的按鈕或說明。 */
export function Group({ id, title, hint, action, children, foot, className }: {
  id: string; title: ReactNode; hint?: ReactNode; action?: ReactNode; children?: ReactNode; foot?: ReactNode; className?: string;
}) {
  return (
    <Card padded={false} aria-labelledby={id} className={className}>
      <CardHeader id={id} title={title} action={action} className={cn(EDGE, 'pt-4 tablet:pt-5', hint ? 'pb-0.5' : 'pb-1')} />
      {hint && <p className={cn(EDGE, 'type-body pb-1.5 text-pretty text-text2 [overflow-wrap:anywhere]')}>{hint}</p>}
      {children && <ul className="plan-rows">{children}</ul>}
      {foot && <div className={cn(EDGE, 'grid gap-3 pt-1 pb-4 tablet:pb-5')}>{foot}</div>}
    </Card>
  );
}

/** 一列設定：名稱、一句說明、目前的值。給 href 或 onClick 才會出現箭頭。 */
export function Setting({ name, hint, value, href, onClick, tone, icon }: {
  name: ReactNode; hint?: ReactNode; value?: ReactNode; href?: string; onClick?: () => void; tone?: 'warn' | 'danger'; icon?: ReactNode;
}) {
  return (
    <li>
      <Row
        icon={icon} href={href} onClick={onClick} detail={hint}
        title={tone === 'danger' ? <span className="text-danger">{name}</span> : name}
        amount={value === undefined ? undefined : <span className={cn('type-body [overflow-wrap:anywhere]', tone === 'warn' ? 'font-semibold text-warn' : 'font-normal text-text2')}>{value}</span>}
        trailing={(href || onClick) && <ChevronRight aria-hidden="true" strokeWidth={1.75} className="-me-1 size-[1.125rem] shrink-0 text-text3" />}
      />
    </li>
  );
}

/** 一列開關，按了馬上生效。 */
export function SwitchSetting(props: Parameters<typeof Switch>[0]) {
  return <li><Switch {...props} className={cn('ui-row min-h-row-phone desktop:min-h-row-desktop', props.className)} /></li>;
}
