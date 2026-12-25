// 圖表展示頁自己的設定。它是另一個小專案，正式建置（next build）只看根目錄的 app/，不會包含這裡。
import path from 'node:path';
import type { NextConfig } from 'next';

const root = path.resolve(process.cwd());

const config: NextConfig = {
  output: 'export',
  distDir: 'out',
  outputFileTracingRoot: root,
  typescript: { ignoreBuildErrors: true },   // 型別由根目錄的 npm run typecheck 檢查
  experimental: { externalDir: true },
  webpack(webpack) {
    webpack.resolve.alias['@'] = root;
    return webpack;
  },
};
export default config;
