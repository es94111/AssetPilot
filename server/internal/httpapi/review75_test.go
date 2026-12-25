package httpapi

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// 審查 75：登入後的額度放寬成 3,000 次，收據辨識也跟著放寬五倍。每一次都要付費給辨識服務，
// 它自己沒有另外的額度，所以至少要維持 v7.0.1 的每 15 分鐘 600 次。
func TestReview75ReceiptScanKeepsOldLimit(t *testing.T) {
	scans := 0
	gate := newGate(EntryOptions{
		Env: config.FromMap(nil), Now: func() time.Time { return time.Unix(1_798_000_000, 0) },
		ClientIP: func(*http.Request) string { return "203.0.113.1" },
	}, http.HandlerFunc(func(http.ResponseWriter, *http.Request) { scans++ }))
	for range 3000 {
		r := httptest.NewRequest("POST", "/api/transactions/receipt-ocr", nil)
		r.Header.Set("Cookie", "authToken=x")
		r.Header.Set("Origin", "http://"+r.Host)
		gate.ServeHTTP(httptest.NewRecorder(), r)
	}
	if scans == 0 || scans > 600 {
		t.Errorf("15 分鐘內放行了 %d 次收據辨識，應在 1 到 600 次之間", scans)
	}
}
