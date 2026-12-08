import type { Metadata } from "next";
import localFont from "next/font/local";
import "./globals.css";
import { getDictionary, getTranslator } from "@/lib/i18n/getDictionary";
import { DEFAULT_LOCALE, HTML_DIR, HTML_LANG } from "@/lib/i18n/config";
import { I18nProvider } from "@/components/i18n/I18nProvider";
import { ToastProvider } from "@/components/ui/Toast";
import { frameColorId, lightFrameColor, themeInitScript } from "@/lib/themeScript";

const notoSansTc = localFont({
  src: "./fonts/NotoSansTC-UI.woff2",
  weight: "100 900",
  display: "swap",
  variable: "--font-zh",
});

const nunito = localFont({
  src: "./fonts/Nunito-Variable.woff2",
  weight: "200 1000",
  display: "swap",
  variable: "--font-sans",
});

export async function generateMetadata(): Promise<Metadata> {
  const t = getTranslator();

  return {
    title: t("public.common.metadataTitle"),
    description: t("public.common.metadataDescription"),
    applicationName: "AssetPilot",
    manifest: "/manifest.webmanifest",
    appleWebApp: {
      capable: true,
      title: "AssetPilot",
      statusBarStyle: "default",
    },
    icons: {
      icon: "/favicon.svg",
      apple: "/icons/icon-192.png",
    },
  };
}

export default async function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  const locale = DEFAULT_LOCALE;
  const dict = getDictionary();

  return (
    <html lang={HTML_LANG[locale]} dir={HTML_DIR[locale]} suppressHydrationWarning>
      <head>
        <meta id={frameColorId} name="theme-color" content={lightFrameColor} suppressHydrationWarning />
        <script dangerouslySetInnerHTML={{ __html: themeInitScript }} />
      </head>
      <body className={`${notoSansTc.variable} ${nunito.variable} antialiased`}>
        <I18nProvider locale={locale} dict={dict}>
          <ToastProvider>{children}</ToastProvider>
        </I18nProvider>
      </body>
    </html>
  );
}
