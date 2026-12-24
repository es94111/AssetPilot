// tests/e2e/support/setup.ts — 測試開始前編譯 testkit，建立測試資料時使用。
import { spawnSync } from 'node:child_process';
import { TESTKIT } from './testUser';

export default function setup(): void {
  const { status, error } = spawnSync('go', ['build', '-o', TESTKIT, './cmd/testkit'], { cwd: 'server', stdio: 'inherit' });
  if (error) throw new Error(`找不到 Go，請先安裝 server/go.mod 指定的版本：${error.message}`);
  if (status !== 0) throw new Error('testkit 編譯失敗');
}
