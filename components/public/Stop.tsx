import type { ReactNode } from 'react';
import { EntryFlight, EntryPage, EntrySky } from '@/components/public/EntrySky';

/** 到不了想去的地方：錯誤與找不到頁面。飛機停在山前，下面是原因和可以按的按鈕。Go 的 error.html 是同一個樣子。 */
export function StopPage({ title, hint, children }: { title: ReactNode; hint: ReactNode; children: ReactNode }) {
  return (
    <EntryPage>
      <main className="entry-air entry-full">
        <EntrySky />
        <div className="mx-auto flex w-full max-w-[26rem] flex-1 flex-col items-center justify-center px-5 pt-10 pb-4 text-center">
          <p className="type-row mb-4 inline-flex items-center gap-2.5 font-semibold"><img src="/logo.svg" alt="" width="36" height="36" className="size-9" />AssetPilot</p>
          <h1 className="type-title text-balance">{title}</h1>
          <p className="type-row mt-3 font-normal text-balance text-sky-text2">{hint}</p>
          <div className="mt-7 flex flex-wrap justify-center gap-3">{children}</div>
        </div>
        <EntryFlight landed />
      </main>
    </EntryPage>
  );
}
