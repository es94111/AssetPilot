//go:build parity

package routes

import (
	"net/http"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
)

func init() {
	add("parity-probe", registerProbe)
	add("parity-demo", registerDemo)
}

// named 表示 GO_ROUTES 明確寫了這個群組。這裡的群組不隨 all 開啟，
// 才不會和正式群組搶同一個路徑。
func named(d *core.Deps, group string) bool {
	return slices.Contains(strings.Split(d.Env.Get("GO_ROUTES"), ","), group)
}

type probeResult struct {
	Now   int64    `json:"now"`
	ID    string   `json:"id"`
	Calls []int    `json:"calls"`
	Owned []string `json:"owned"`
}

// registerProbe 供 twins.mjs 在送出劇本前自我檢查：時鐘、識別碼與模擬連線都要接通。
// 每次 --go 都會自動加上這個群組。
func registerProbe(rt *httpapi.Router, d *core.Deps) {
	if !named(d, "parity-probe") {
		return
	}
	rt.API("parity-probe", "GET /api/parity-probe", func(r *http.Request) (*httpapi.Response, error) {
		out := probeResult{Now: d.NowMS(), ID: ids.UUID(), Owned: rt.Owned()}
		for _, target := range r.URL.Query()["url"] {
			req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, target, nil)
			if err != nil {
				return nil, err
			}
			res, err := d.HTTP.Do(req)
			if err != nil {
				out.Calls = append(out.Calls, 0) // 0 表示連線被擋下
				continue
			}
			if err := res.Body.Close(); err != nil {
				return nil, err
			}
			out.Calls = append(out.Calls, res.StatusCode)
		}
		return httpapi.JSON(http.StatusOK, out)
	})
}

// registerDemo 示範一個真的由 Go 回應、又和 Node 逐欄比對的操作。
func registerDemo(rt *httpapi.Router, d *core.Deps) {
	if !named(d, "parity-demo") {
		return
	}
	rt.API("parity-demo", "GET /api/health", func(*http.Request) (*httpapi.Response, error) {
		resp, err := httpapi.JSON(http.StatusOK, map[string]string{"status": "ok"})
		if err != nil {
			return nil, err
		}
		resp.Header.Set("Cache-Control", "no-store")
		return resp, nil
	})
}
