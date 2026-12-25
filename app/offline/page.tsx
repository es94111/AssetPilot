import type { Metadata } from 'next';
import { EntryFlight, EntryPage, EntrySky } from '@/components/public/EntrySky';
import { buttonVariants } from '@/components/ui/button';
import { getTranslator } from '@/lib/i18n/getDictionary';

// 離線頁：Service Worker 在導覽請求失敗時回退至此頁（見 public/sw.js）。
// 只用全站的樣式和寫在頁面裡的圖，不需要其他檔案；按鈕是一般連結，JavaScript 沒有載入也能用。

export async function generateMetadata(): Promise<Metadata> {
  const t = getTranslator();
  return {
    title: t('ui.entry.offline.title'),
    robots: { index: false, follow: false },
  };
}

export default function OfflinePage() {
  const t = getTranslator();
  return (
    <EntryPage>
      <main className="entry-air entry-full">
        <EntrySky />
        <div className="mx-auto flex w-full max-w-[26rem] flex-1 flex-col items-center justify-center px-5 pt-10 pb-4 text-center">
          <h1 className="type-title">{t('ui.entry.offline.title')}</h1>
          <p className="type-row mt-3 text-pretty text-sky-text2">{t('ui.entry.offline.body')}</p>
          <p className="type-body mt-2 text-pretty text-sky-text2">{t('ui.entry.offline.draft')}</p>
          <div className="mt-7 flex flex-wrap justify-center gap-3">
            {/* 空的網址就是重新讀取現在這一頁：離線時網址列仍是原本要去的地方。 */}
            <a href="" className={buttonVariants({ size: 'lg' })}>{t('ui.entry.offline.retry')}</a>
            <a href="/finance/transactions" className={buttonVariants({ size: 'lg', variant: 'outline' })}>{t('ui.entry.offline.transactions')}</a>
          </div>
        </div>
        <EntryFlight landed />
      </main>
    </EntryPage>
  );
}
