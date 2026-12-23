// 用 --import 載入。server/testdata 的程式照常寫 ../../lib/db.ts 或 next/server，
// 實際載入的是參考版本的檔案與套件，不是現在的工作樹。
import { registerHooks } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { referenceDir, repository } from './reference.mjs';

const reference = referenceDir();
const inside = (dir, file) => file.startsWith(dir + path.sep);
const testdata = path.join(repository, 'server', 'testdata');
const packages = pathToFileURL(path.join(reference, 'package.json')).href;

registerHooks({
  resolve(specifier, context, next) {
    if (!context.parentURL?.startsWith('file:') || !inside(testdata, fileURLToPath(context.parentURL))) return next(specifier, context);
    if (/^\.\.?\//.test(specifier)) {
      const url = new URL(specifier, context.parentURL);
      const file = fileURLToPath(url);
      if (!inside(repository, file) || inside(path.join(repository, 'server'), file)) return next(specifier, context);
      return next(pathToFileURL(path.join(reference, path.relative(repository, file))).href + url.search, context);
    }
    if (/^(node:|file:|data:|\/)/.test(specifier)) return next(specifier, context);
    return next(specifier, { ...context, parentURL: packages });
  },
});
