package httpapi

import (
	"math"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/jsin"
)

type versionError struct {
	Error           string `json:"error"`
	Code            string `json:"code"`
	ServerUpdatedAt int64  `json:"serverUpdatedAt,omitzero"`
}

// CheckVersion 對應 assertOptimisticLock：用戶端看到的版本和資料庫不同時拒絕修改（樂觀鎖）。
//
// updatedAt 必須是上鎖後才讀到的值，expected 是用戶端送來的 expected_updated_at。
// 找不到資料列時改回傳 VersionNotFound，Node 會先檢查這一項。
func CheckVersion(updatedAt int64, expected any) error {
	want := jsin.Number(expected)
	if math.IsInf(want, 0) || !(want > 0) {
		return RejectBody(http.StatusBadRequest, versionError{Error: "請帶 expected_updated_at", Code: "MissingExpectedUpdatedAt"})
	}
	if float64(updatedAt) != want {
		return RejectBody(http.StatusConflict, versionError{
			Error: "此筆已被其他裝置修改，請重新整理後再操作", Code: "OptimisticLockConflict", ServerUpdatedAt: updatedAt,
		})
	}
	return nil
}

// VersionNotFound 是要修改的資料已經不存在時的回應。
func VersionNotFound() error {
	return RejectBody(http.StatusNotFound, versionError{Error: "NotFound", Code: "NotFound"})
}
