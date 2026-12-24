// 把 fixture.mjs 的 10 萬筆資料存成範本，登入憑證寫到 HOME。由 prepare.mjs 以子程序執行。
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { setup } from './fixture.mjs';

writeFileSync(join(process.env.HOME, 'base.json'), JSON.stringify(await setup()));
process.exit();
