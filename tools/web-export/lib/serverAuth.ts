// 靜態匯出時取代 lib/serverAuth.ts。登入檢查由 Go 在送出檔案前處理
// （server/internal/web），建置時沒有登入的人，也不連資料庫。
export async function requireServerAuth(_returnTo?: string): Promise<void> {}

export async function requireLedgerSettingsAuth(_searchParams: unknown): Promise<void> {}
