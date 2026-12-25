package parity

import (
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/station"
)

func TestMCPToolListChangesOnly(t *testing.T) {
	const route = "mcp POST /api/mcp"
	const ping = "event: message\ndata: " + `{"result":{},"jsonrpc":"2.0","id":1}` + "\n\n"
	const original = ping + "event: message\ndata: " + `{"result":{"tools":[{"name":"list_accounts","description":"查詢帳戶清單（含餘額、幣別）","annotations":{"readOnlyHint":true}}]},"jsonrpc":"2.0","id":2}` + "\n\n"
	next := MCPToolStream(original)
	if strings.Count(next, `"readOnlyHint":true`) != 4 || !strings.HasPrefix(next, ping) {
		t.Fatalf("工具數量、唯讀權限或其他事件有誤：%s", next)
	}
	serve := func(body, trace string) *Side {
		s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Type", "text/event-stream")
			w.Header().Set(station.RouteHeader, trace)
			if _, err := io.WriteString(w, body); err != nil {
				t.Error(err)
			}
		}))
		t.Cleanup(s.Close)
		return &Side{Base: s.URL, HTTP: s.Client()}
	}
	for _, tc := range []struct {
		reply, trace string
		match        bool
	}{
		{original, "", true}, // Node 對 Node
		{original, route, false},
		{next, route, true},
		{next, station.Forwarded, false},
		{strings.Replace(next, "list_tags", "other", 1), route, false},
		{strings.Replace(next, `"readOnlyHint":true`, `"readOnlyHint":false`, 1), route, false},
		{strings.Replace(next, `"id":1`, `"id":3`, 1), route, false},
	} {
		diffs, err := Run(serve(original, ""), serve(tc.reply, tc.trace), []Case{{Name: "batch", Method: "POST", Path: "/api/mcp"}})
		if err != nil || (len(diffs) == 0) != tc.match {
			t.Errorf("應相符=%v，差異 %v，錯誤 %v", tc.match, diffs, err)
		}
	}
}
