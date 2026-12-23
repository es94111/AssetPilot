// 靜態匯出時取代 lib/auth.ts。首頁只匯出未登入的樣子，
// 已登入的人由 Go 轉到 /dashboard。
export async function getSession(): Promise<string | null> {
  return null;
}
