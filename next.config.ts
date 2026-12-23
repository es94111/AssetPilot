import { readFileSync } from 'node:fs';
import path from 'node:path';
import type { NextConfig } from 'next';
import { PHASE_DEVELOPMENT_SERVER } from 'next/constants.js';
import { withSentryConfig } from '@sentry/nextjs/config';

// 修正：worktree 根目錄需明確指定，避免 Next.js 誤用父目錄的 package-lock.json
const PROJECT_ROOT = process.cwd();

// Sentry release 名稱與版號一致（SENTRY_RELEASE 可覆寫）。
function readPackageVersion(): string {
  try {
    const pkg = JSON.parse(
      readFileSync(path.join(PROJECT_ROOT, 'package.json'), 'utf8'),
    ) as { version?: string };
    return pkg.version || '0.0.0';
  } catch {
    return '0.0.0';
  }
}

const sentryRelease =
  process.env.SENTRY_RELEASE ||
  process.env.NEXT_PUBLIC_SENTRY_RELEASE ||
  readPackageVersion();

// Source map 上傳需要 auth token＋org＋project 三者齊全；缺任一就安靜跳過，
// 本機與自托管建置不失敗。auth token 只在建置環境使用（Docker BuildKit
// secret mount／CI secret），不得寫入映像或版控。
const sentryUploadEnabled = Boolean(
  process.env.SENTRY_AUTH_TOKEN &&
    process.env.SENTRY_ORG &&
    process.env.SENTRY_PROJECT,
);

// 正式環境沒有 Node：next build 只匯出靜態網頁，由 Go（server/）送出。
// API、標頭、轉址與登入檢查都在 Go，這裡只有開發時把這些網址轉過去。
const GO_PATHS = ['/api/:path*', '/monitoring', '/oauth/:path*', '/.well-known/:path*'];

const nextConfig: NextConfig = {
  output: 'export',
  distDir: 'web-dist', // 匯出的位置，建置過程的檔案仍在 .next
  env: {
    // 瀏覽器端 release 與 source map 上傳使用同一名稱。
    NEXT_PUBLIC_SENTRY_RELEASE: sentryRelease,
  },
  outputFileTracingRoot: PROJECT_ROOT,
  allowedDevOrigins: ['127.0.0.1', 'localhost'],
  // Next 16 still checks for the old typescript/lib/typescript.js path, which
  // TS 7 no longer ships. `npm run build` runs `npm run typecheck` first;
  // @typescript/native-preview keeps Next from auto-installing legacy TS.
  typescript: { ignoreBuildErrors: true },
  experimental: {
    optimizePackageImports: ['lucide-react', 'date-fns', 'decimal.js'],
  },
  webpack(config) {
    // 強制 webpack 優先使用 worktree 的 node_modules，避免 Next.js workspace root 偵測錯誤
    // 導致 client bundle 與 RSC server 使用不同的 next 路徑，造成 module ID 不一致
    config.resolve = {
      ...config.resolve,
      // Next 16 cannot load tsconfig paths through TS 7's new package shape,
      // so keep the existing @/* alias explicit here.
      alias: {
        ...(config.resolve?.alias ?? {}),
        '@': PROJECT_ROOT,
      },
      modules: [
        path.resolve(PROJECT_ROOT, 'node_modules'),
        'node_modules',
      ],
    };
    return config;
  },
};

const sentryOptions = {
  org: process.env.SENTRY_ORG,
  project: process.env.SENTRY_PROJECT,
  authToken: process.env.SENTRY_AUTH_TOKEN,
  // 自托管／未啟用時不向 Sentry 回報外掛遙測。
  telemetry: false,
  silent: !sentryUploadEnabled,
  widenClientFileUpload: true,
  sourcemaps: {
    upload: sentryUploadEnabled,
    // 不論是否上傳，client source map 都不留在公開建置產物中。
    delete: true,
  },
  release: {
    name: sentryRelease,
    create: sentryUploadEnabled,
    finalize: sentryUploadEnabled,
  },
  bundleSizeOptimizations: {
    excludeDebugStatements: true,
  },
};

export default function config(phase: string) {
  if (phase !== PHASE_DEVELOPMENT_SERVER) return withSentryConfig(nextConfig, sentryOptions);
  const go = process.env.GO_DEV_URL;
  if (!go) throw new Error('請用 npm run dev 啟動，它會一起啟動 Go');
  return withSentryConfig({
    ...nextConfig,
    output: undefined,
    distDir: '.next',
    rewrites: async () => GO_PATHS.map((source) => ({ source, destination: go + source })),
  }, sentryOptions);
}
