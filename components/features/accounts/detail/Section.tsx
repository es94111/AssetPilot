import type { ReactNode } from 'react';

/** 明細裡的一段。右邊最多一個連結。 */
export function Section({ title, link, children }: { title: string; link?: ReactNode; children: ReactNode }) {
  return (
    <section>
      <div className="flex min-h-12 flex-wrap items-center justify-between gap-x-3"><h4 className="type-section">{title}</h4>{link}</div>
      {children}
    </section>
  );
}
