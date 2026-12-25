import type { StaticImageData } from 'next/image';
import accountsDesktopDark from './shots/accounts-desktop-dark.webp';
import accountsDesktopLight from './shots/accounts-desktop-light.webp';
import accountsPhoneDark from './shots/accounts-phone-dark.webp';
import accountsPhoneLight from './shots/accounts-phone-light.webp';
import addDesktopDark from './shots/add-desktop-dark.webp';
import addDesktopLight from './shots/add-desktop-light.webp';
import addPhoneDark from './shots/add-phone-dark.webp';
import addPhoneLight from './shots/add-phone-light.webp';
import homeDesktopDark from './shots/home-desktop-dark.webp';
import homeDesktopLight from './shots/home-desktop-light.webp';
import homePhoneDark from './shots/home-phone-dark.webp';
import homePhoneLight from './shots/home-phone-light.webp';
import investDesktopDark from './shots/invest-desktop-dark.webp';
import investDesktopLight from './shots/invest-desktop-light.webp';
import investPhoneDark from './shots/invest-phone-dark.webp';
import investPhoneLight from './shots/invest-phone-light.webp';
import transactionsDesktopDark from './shots/transactions-desktop-dark.webp';
import transactionsDesktopLight from './shots/transactions-desktop-light.webp';
import transactionsPhoneDark from './shots/transactions-phone-dark.webp';
import transactionsPhoneLight from './shots/transactions-phone-light.webp';
import { getTranslator } from '@/lib/i18n/getDictionary';
import styles from './Screens.module.css';

/** 示範帳本的真畫面，用 tools/public-shots.mjs 拍。 */
const SCREENS = [
  { id: 'home', desktop: [homeDesktopLight, homeDesktopDark], phone: [homePhoneLight, homePhoneDark] },
  { id: 'transactions', desktop: [transactionsDesktopLight, transactionsDesktopDark], phone: [transactionsPhoneLight, transactionsPhoneDark] },
  { id: 'add', desktop: [addDesktopLight, addDesktopDark], phone: [addPhoneLight, addPhoneDark] },
  { id: 'accounts', desktop: [accountsDesktopLight, accountsDesktopDark], phone: [accountsPhoneLight, accountsPhoneDark] },
  { id: 'invest', desktop: [investDesktopLight, investDesktopDark], phone: [investPhoneLight, investPhoneDark] },
] as const;

/**
 * 電腦與手機的畫面，用上面的選項切換。切換只用 CSS，不需要 JavaScript。
 * 沒有顯示的圖片（別的頁、另一種深淺色、手機上的電腦版）設成 lazy，瀏覽器不會下載。
 */
export default function Screens() {
  const t = getTranslator();
  return (
    <fieldset className={styles.screens}>
      <legend className="sr-only">{t('ui.entry.home.shots')}</legend>
      <div className={styles.stage}>
        {SCREENS.map(({ id, desktop, phone }) => {
          const name = t(`ui.entry.home.shot.${id}`);
          return (
            <div key={id} data-screen={id} id={`screen-${id}`} className={styles.pair}>
              <Shot images={desktop} alt={t('ui.entry.home.shot.desktopAlt', { name })} className={styles.desktop} />
              <Shot images={phone} alt={t('ui.entry.home.shot.phoneAlt', { name })} className={styles.phone} />
            </div>
          );
        })}
      </div>
      <div className={styles.tabs}>
        {SCREENS.map(({ id }) => (
          <label key={id} className={styles.tab}>
            <input type="radio" name="screen" value={id} defaultChecked={id === 'home'} aria-controls={`screen-${id}`} aria-describedby={`about-${id}`} />
            <span>{t(`ui.entry.home.shot.${id}`)}</span>
          </label>
        ))}
      </div>
      {SCREENS.map(({ id }) => <p key={id} data-screen={id} id={`about-${id}`} className={styles.about}>{t(`ui.entry.home.shot.${id}Text`)}</p>)}
      <p className={styles.note}>{t('ui.entry.home.shotNote')}</p>
    </fieldset>
  );
}

function Shot({ images: [light, dark], alt, className }: { images: readonly [StaticImageData, StaticImageData]; alt: string; className: string }) {
  const image = ({ src, width, height }: StaticImageData, theme: string) => <img src={src} width={width} height={height} alt={alt} loading="lazy" decoding="async" data-theme={theme} />;
  return <div className={className}>{image(light, 'light')}{image(dark, 'dark')}</div>;
}
