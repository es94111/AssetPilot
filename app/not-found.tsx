import type { Metadata } from 'next';
import { StopPage } from '@/components/public/Stop';
import { buttonVariants } from '@/components/ui/button';
import { getTranslator } from '@/lib/i18n/getDictionary';

export async function generateMetadata(): Promise<Metadata> {
  return { title: getTranslator()('ui.outside.missing.meta'), robots: { index: false, follow: false } };
}

/** 找不到頁面。Go 對不存在的網址送出這一頁（404.html），登入與沒登入的人都看得到，所以按鈕是一般連結。 */
export default function NotFound() {
  const t = getTranslator();
  return (
    <StopPage title={t('ui.outside.missing.title')} hint={t('ui.outside.missing.hint')}>
      {/* 已經登入的人由 Go 帶到帳本首頁，沒登入的人看到介紹頁。 */}
      <a href="/" className={buttonVariants({ size: 'lg' })}>{t('ui.outside.missing.home')}</a>
      <a href="/finance/transactions" className={buttonVariants({ size: 'lg', variant: 'outline' })}>{t('ui.outside.missing.transactions')}</a>
    </StopPage>
  );
}
