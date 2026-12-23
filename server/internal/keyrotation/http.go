package keyrotation

import (
	"errors"
	"net/http"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const bodyLimit = 1 << 20

type handlers struct{ *Service }

// Register 登記後台的金鑰輪替設定。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{From(d)}
	const path = "/api/admin/keyring-rotation"
	rt.API("admin", "GET "+path, d.Access.Admin(h.status))
	rt.API("admin", "PUT "+path, d.Access.Admin(h.update))
	rt.API("admin", "POST "+path, d.Access.Admin(h.action))
}

type errorBody struct {
	Error string `json:"error"`
	Code  string `json:"code"`
}

// failure 對應 errorResponse。
func (h handlers) failure(err error) error {
	var known *Error
	switch {
	case errors.As(err, &known):
		status := http.StatusConflict
		if strings.HasPrefix(known.Code, "INVALID_") {
			status = http.StatusBadRequest
		}
		return httpapi.RejectBody(status, errorBody{known.Message, known.Code})
	case store.IsUnavailable(err):
		return err
	}
	h.d.Log.Error("後台的金鑰輪替操作失敗", "event", "keyring_rotation_admin_failed", "err", err)
	return httpapi.Reject(http.StatusInternalServerError, "金鑰輪換設定操作失敗")
}

func (h handlers) status(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	status, err := h.Status(r.Context())
	if err != nil {
		return nil, h.failure(err)
	}
	return httpapi.JSON(http.StatusOK, status)
}

// saved 是修改成功後的回應，附上最新的狀態。
func (h handlers) saved(r *http.Request) (*httpapi.Response, error) {
	status, err := h.Status(r.Context())
	if err != nil {
		return nil, h.failure(err)
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success bool    `json:"success"`
		Status  *Status `json:"status"`
	}{true, status})
}

func read(r *http.Request) (any, error) {
	body, err := jsin.ReadLimited(r, bodyLimit)
	if err != nil {
		return nil, httpapi.Reject(http.StatusBadRequest, "無效的 JSON 請求")
	}
	return body, nil
}

func (h handlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, err := read(r)
	if err != nil {
		return nil, err
	}
	fields, isObject := body.(map[string]any)
	if _, isArray := body.([]any); !isObject && !isArray { // JavaScript 的陣列也是物件，留給下面檢查欄位
		return nil, httpapi.Reject(http.StatusBadRequest, "無效的金鑰輪換設定")
	}
	in, err := parseSettings(fields)
	if err == nil {
		err = h.saveSettings(r.Context(), in, id.OwnerID)
	}
	if err != nil {
		return nil, h.failure(err)
	}
	h.d.Audit.SensitiveAction(r, id, "admin.keyring_rotation.settings_update", "", struct {
		Changed string `json:"changed_fields"`
	}{"expectedInstanceCount,backupConfirmation,scheduleSettings"})
	return h.saved(r)
}

func (h handlers) action(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, err := read(r)
	if err != nil {
		return nil, err
	}
	fields, _ := body.(map[string]any)
	purpose, _ := fields["purpose"].(string)
	// Node 檢查時先轉成文字，["pause"] 也會通過，之後卻因為不等於 "pause" 而當成繼續。
	if action := jsin.Text(fields["action"]); !supported(purpose) || action != "pause" && action != "resume" {
		return nil, httpapi.Reject(http.StatusBadRequest, "無效的用途或操作")
	}
	pause, name, changed := fields["action"] == "pause", "admin.keyring_rotation.resume", "resumed"
	if pause {
		name, changed = "admin.keyring_rotation.pause", "paused"
	}
	if err := h.setPaused(r.Context(), purpose, pause, id.OwnerID); err != nil {
		return nil, h.failure(err)
	}
	h.d.Audit.SensitiveAction(r, id, name, "", struct {
		Purpose string `json:"purpose"`
		Changed string `json:"changed_fields"`
	}{purpose, changed})
	return h.saved(r)
}
