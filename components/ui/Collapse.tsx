'use client';

import { Collapsible } from '@base-ui/react/collapsible';
import type { ReactNode } from 'react';
import { cn } from '@/lib/utils';

/** 清單裡按一列才展開的內容。按鈕自己寫 aria-expanded；關起來後內容不留在畫面上。自成一塊、有標題的用 <Disclosure>。 */
export function Collapse({ open, children, className }: { open: boolean; children: ReactNode; className?: string }) {
  return (
    <Collapsible.Root open={open}>
      <Collapsible.Panel className={cn('ui-collapse', className)}>{children}</Collapsible.Panel>
    </Collapsible.Root>
  );
}
