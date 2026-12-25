import type { ReactNode } from 'react';
import '@/app/globals.css';
import '@/app/tokens.css';
import './demo.css';

export const metadata = { title: '圖表展示' };

export default function Layout({ children }: { children: ReactNode }) {
  return <html lang="zh-Hant-TW"><body>{children}</body></html>;
}
