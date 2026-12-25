import type { ReactNode } from 'react';
import AppLayout from '@/components/layout/AppLayout';

/** 登入後的頁面共用同一個外框。換頁時外框留著，只換中間的內容。 */
export default function ShellLayout({ children }: { children: ReactNode }) {
  return <AppLayout>{children}</AppLayout>;
}
