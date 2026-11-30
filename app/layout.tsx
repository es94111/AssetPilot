import type { Metadata, Viewport } from "next";
import localFont from "next/font/local";
import "./globals.css";
import { getDictionary, getTranslator } from "@/lib/i18n/getDictionary";
import { DEFAULT_LOCALE, HTML_DIR, HTML_LANG } from "@/lib/i18n/config";
import { I18nProvider } from "@/components/i18n/I18nProvider";
import { ToastProvider } from "@/components/ui/Toast";
import { themeInitScript } from "@/lib/themeScript";

// 標題字與內文字皆走圓潤可愛路線：Quicksand 負責柔和標題，Nunito 負責清晰內文與等寬數字。
const quicksand = localFont({
  src: "./fonts/Quicksand-Variable.woff2",
  weight: "300 700",
  display: "swap",
  variable: "--font-display",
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

// theme-color 需與 manifest 的 theme_color 一致，讓 Android 安裝後的狀態列與
// standalone 視窗外框相符（Next.js 16 要求 themeColor 由 viewport 匯出）。
export function generateViewport(): Viewport {
  return {
    themeColor: [
      { media: "(prefers-color-scheme: light)", color: "#b83d5d" },
      { media: "(prefers-color-scheme: dark)", color: "#191416" },
    ],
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
        <script dangerouslySetInnerHTML={{ __html: themeInitScript }} />
      </head>
      <body className={`${nunito.variable} ${quicksand.variable} antialiased`}>
        <I18nProvider locale={locale} dict={dict}>
          <ToastProvider>{children}</ToastProvider>
        </I18nProvider>
      </body>
    </html>
  );
}
