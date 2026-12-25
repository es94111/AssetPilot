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

// CheckIfSent 只在請求帶了 expectedUpdatedAt 時核對版本，用在後來才加上版本檢查的 API。
// 已經上架的 App 和 v6 的網頁不會送，照舊直接修改。
func CheckIfSent(updatedAt int64, body jsin.Body) error {
	expected := body["expectedUpdatedAt"]
	if expected == nil {
		return nil
	}
	return CheckVersion(updatedAt, expected)
}

// NextVersion 是修改之後的 updatedAt。一定比目前的大，同一毫秒內的兩次修改或主機往回校時，
// 才不會讓拿著舊版本的人蓋掉別人的修改。
func NextVersion(nowMS, updatedAt int64) int64 { return max(nowMS, updatedAt+1) }

// VersionNotFound 是要修改的資料已經不存在時的回應。
func VersionNotFound() error {
	return RejectBody(http.StatusNotFound, versionError{Error: "NotFound", Code: "NotFound"})
}
