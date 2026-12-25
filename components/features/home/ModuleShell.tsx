'use client';

import { Component, type ReactNode } from 'react';
import { Card, CardHeader } from '@/components/ui/Card';
import { ErrorState } from '@/components/ui/AsyncState';
import type { HomeModule } from '@/lib/dashboardPreferences';

/** 首頁一塊的外框：標題只連到一個地方。清單要整列能按時 padded 設 false。 */
export function ModuleCard({ id, title, link, action, padded = true, children }: {
  id: HomeModule;
  title: string;
  link?: { href: string; label: string };
  action?: ReactNode;
  padded?: boolean;
  children: ReactNode;
}) {
  const heading = `home-${id}`;
  return (
    <Card padded={padded} aria-labelledby={heading} data-home-module={id} className={padded ? 'desktop:px-6' : undefined}>
      <CardHeader id={heading} title={title} link={link} action={action} className={padded ? undefined : 'px-4 pt-4 pb-1 tablet:px-5 tablet:pt-5 desktop:px-6'} />
      {children}
    </Card>
  );
}

/** 卡片裡讀不到的那一塊，其他卡片不受影響。 */
export function ModuleError({ error, onRetry }: { error?: unknown; onRetry: () => void }) {
  return <ErrorState error={error} onRetry={onRetry} className="bg-transparent px-2 py-4" />;
}

/** 某一塊畫不出來時，只有那一塊換成錯誤說明。 */
export class ModuleBoundary extends Component<{ children: ReactNode; onRetry: () => void }, { failed: boolean }> {
  state = { failed: false };

  static getDerivedStateFromError() {
    return { failed: true };
  }

  render() {
    if (!this.state.failed) return this.props.children;
    return <Card><ModuleError onRetry={() => { this.setState({ failed: false }); this.props.onRetry(); }} /></Card>;
  }
}
