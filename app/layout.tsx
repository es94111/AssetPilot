import type { Metadata, Viewport } from "next";
import localFont from "next/font/local";
import "./globals.css";
import "./fonts/noto-sans-tc-more.css";
import { getTranslator } from "@/lib/i18n/getDictionary";
import { DEFAULT_LOCALE, HTML_DIR, HTML_LANG } from "@/lib/i18n/config";
import { ToastProvider } from "@/components/ui/Toast";
import { displayPreferencesInitScript } from "@/lib/displayPreferencesScript";
import { earlyInputScript } from "@/lib/earlyInputScript";
import { frameColorId, lightFrameColor, themeInitScript } from "@/lib/themeScript";

const barlow = localFont({
  src: [
    { path: "./fonts/Barlow-400.woff2", weight: "400" },
    { path: "./fonts/Barlow-500.woff2", weight: "500" },
    { path: "./fonts/Barlow-600.woff2", weight: "600" },
    { path: "./fonts/Barlow-700.woff2", weight: "700" },
  ],
  display: "swap",
  variable: "--font-latin",
});

const notoSansTc = localFont({
  src: "./fonts/NotoSansTC-UI.woff2",
  weight: "100 900",
  display: "swap",
  adjustFontFallback: false,
  variable: "--font-zh",
});

// 畫面延伸到瀏海與底部手勢條後面，外框用 env(safe-area-inset-*) 留位置。
export const viewport: Viewport = { width: "device-width", initialScale: 1, viewportFit: "cover" };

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
      icon: [{ url: "/favicon.svg", type: "image/svg+xml" }],
      apple: "/icons/apple-touch-icon-v9.png",
    },
  };
}

export default async function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  const locale = DEFAULT_LOCALE;

  return (
    // 字型變數要掛在 <html>：tokens.css 的字級在 :root 就會用到它。
    <html
      lang={HTML_LANG[locale]}
      dir={HTML_DIR[locale]}
      className={`${barlow.variable} ${notoSansTc.variable}`}
      suppressHydrationWarning
    >
      <head>
        <meta id={frameColorId} name="theme-color" content={lightFrameColor} suppressHydrationWarning />
        <script dangerouslySetInnerHTML={{ __html: themeInitScript + displayPreferencesInitScript + earlyInputScript }} />
      </head>
      <body className="antialiased">
        <ToastProvider>{children}</ToastProvider>
      </body>
    </html>
  );
}
