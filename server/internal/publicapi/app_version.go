package publicapi

import (
	"encoding/json/jsontext"
	"errors"
	"net/http"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/objectstore"
)

// appManifest 由 App 的發布流程寫入，放在 bucket 最上層，不受 MEGA_S4_PREFIX 影響。
const appManifest = "downloads/app-version.json"

// RegisterApp 登記手機 App 查詢最新版本的端點，群組名稱 app。
func RegisterApp(rt *httpapi.Router, d *core.Deps) {
	rt.API("app", "GET /api/app/version", handlers{d: d}.appVersion)
}

type releaseError struct {
	Error  string `json:"error"`
	Detail string `json:"detail"`
}

// appVersion 不檢查登入狀態是否有效，與 Node 相同；入口只擋下完全沒有 Cookie 的請求。
func (h handlers) appVersion(r *http.Request) (*httpapi.Response, error) {
	status := objectstore.MegaStatus(h.d.Env)
	if !status.Configured {
		return httpapi.JSON(http.StatusServiceUnavailable, struct {
			Error   string   `json:"error"`
			Missing []string `json:"missing"`
		}{"MEGA S4 尚未設定，無法取得 App 版本資訊", status.Missing})
	}
	manifest, err := h.readManifest(r, status)
	if err != nil {
		if r.Context().Err() != nil {
			return nil, err
		}
		code := http.StatusBadGateway
		// 還沒有發布過任何版本時是 404。
		if strings.Contains(err.Error(), "HTTP 404") {
			code = http.StatusNotFound
		}
		return httpapi.JSON(code, releaseError{"尚無已發布的 App 版本", err.Error()})
	}
	resp := httpapi.Bytes(http.StatusOK, "application/json", manifest)
	resp.Header.Set("Cache-Control", "public, max-age=60")
	return resp, nil
}

func (h handlers) readManifest(r *http.Request, status objectstore.Status) ([]byte, error) {
	cfg, err := objectstore.GetConfig(h.d.Env, "MEGA_S4", objectstore.Defaults{
		Endpoint: status.Endpoint, Region: status.Region, Bucket: status.Bucket, Prefix: status.Prefix,
	})
	if err != nil {
		return nil, err
	}
	object, err := objectstore.From(h.d).Get(r.Context(), cfg, appManifest)
	if err != nil {
		return nil, err
	}
	// 對應 response.json()：格式錯誤的檔案不能送給 App。
	manifest := jsontext.Value(strings.TrimPrefix(string(object.Body), "\ufeff"))
	if manifest.Compact(jsontext.AllowDuplicateNames(true), jsontext.AllowInvalidUTF8(true)) != nil {
		return nil, errors.New("App 版本資訊不是有效的 JSON")
	}
	return manifest, nil
}
