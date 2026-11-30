import type { Metadata, Viewport } from "next";
import { Nunito, Zen_Maru_Gothic } from "next/font/google";
import "./globals.css";
import { getDictionary, getTranslator } from "@/lib/i18n/getDictionary";
import { DEFAULT_LOCALE, HTML_DIR, HTML_LANG } from "@/lib/i18n/config";
import { I18nProvider } from "@/components/i18n/I18nProvider";
import { ToastProvider } from "@/components/ui/Toast";
import { themeInitScript } from "@/lib/themeScript";

// 標題字與內文字皆走日系圓潤可愛路線：Zen Maru Gothic 負責柔和標題，Nunito 負責清晰內文與等寬數字。
const zenMaru = Zen_Maru_Gothic({
  weight: ["500", "700", "900"],
  subsets: ["latin"],
  display: "swap",
  preload: false,
  variable: "--font-display",
});

const nunito = Nunito({
  subsets: ["latin"],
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
      <body className={`${nunito.variable} ${zenMaru.variable} antialiased`}>
        <I18nProvider locale={locale} dict={dict}>
          <ToastProvider>{children}</ToastProvider>
        </I18nProvider>
      </body>
    </html>
  );
}
