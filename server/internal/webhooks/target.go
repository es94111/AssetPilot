package webhooks

import (
	"context"
	"net/http"
	"net/netip"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// ValidateURL 對應 validateWebhookUrl：只接受 HTTPS、沒有帳號密碼，也不是本機或內網的網址。
// raw 是 JSON 解析後的值。回傳整理過的網址，結果和 new URL(raw).toString() 相同。錯誤的型別是 *apitoken.Error。
//
// 這裡只看網址文字，不查詢網域。連線前還要用 ResolveTargetAddresses 與 IsBlockedIPAddress
// 檢查每一個位址，再用 PinnedTransport 直接連到檢查過的位址。
func ValidateURL(raw any) (string, error) { return "", errPending }

// ResolveTargetAddresses 對應 resolveTargetAddresses。hostname 不含 IPv6 的中括號，已經是 IP 時直接回傳。
// 查詢失敗、逾時或沒有結果都回傳 nil。Webhook 用 5 秒，通知辨識用 3 秒。
//
// 只要有任何一個位址被 IsBlockedIPAddress 擋下，就不能連線。
// 雙站比對的測試版不查詢網域，固定回傳一個公開位址，由 bridge.mjs 代為查詢。
func ResolveTargetAddresses(ctx context.Context, hostname string, timeout time.Duration) []netip.Addr {
	return nil
}

// IsBlockedIPAddress 對應 isBlockedIpAddress：本機、內網、保留網段，以及把這些位址藏在
// IPv4 對映、NAT64、6to4 裡的 IPv6 都會擋下。看不懂的文字也一律擋下。
func IsBlockedIPAddress(address string) bool { return true }

// PinnedTransport 回傳只會連到 addr 的 Transport，要求的網址仍用原本的主機名稱，
// Host 標頭和憑證檢查才會正確。實際連線的那一刻會再檢查一次位址，被擋的位址連不出去。
//
// 每次請求都用新的連線，只用 HTTP/1.1，也不要求壓縮。標準庫會自動加上 User-Agent，
// Node 不會。要完全相同時把 User-Agent 設成空字串。
// 直接呼叫 RoundTrip 就不會跟隨轉址，改用 http.Client 時要自己設定 CheckRedirect。
//
// 有多個位址時先挑 IPv4，和 Node 相同。雙站比對的測試版會改用 d.HTTP 的模擬連線。
func PinnedTransport(d *core.Deps, addr netip.Addr) http.RoundTripper { return nil }
