package appauth

import (
	"cmp"
	"slices"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// verdict 對應 IntegrityVerdict，只列出會用到的欄位。
type verdict struct {
	RequestDetails struct {
		RequestPackageName string `json:"requestPackageName"`
		Nonce              string `json:"nonce"`
	} `json:"requestDetails"`
	AccountDetails struct {
		AppLicensingVerdict string `json:"appLicensingVerdict"`
	} `json:"accountDetails"`
	AppIntegrity struct {
		AppRecognitionVerdict string `json:"appRecognitionVerdict"`
	} `json:"appIntegrity"`
	DeviceIntegrity struct {
		DeviceRecognitionVerdict []string `json:"deviceRecognitionVerdict"`
	} `json:"deviceIntegrity"`
}

// packageName 對應 getPackageName。
func packageName(env config.Env) string {
	return jsin.Trim(cmp.Or(env.Get("PLAY_INTEGRITY_PACKAGE_NAME"), "com.assetpilot.assetpilot"))
}

// evaluate 對應 evaluateVerdict，回傳不通過的原因。空的代表通過。
func evaluate(v *verdict, wantPackage, expectedNonce string, invalidNonce bool) []string {
	if v == nil {
		return []string{"no_verdict"}
	}
	reasons := []string{}
	if got := v.RequestDetails.RequestPackageName; got != "" && got != wantPackage {
		reasons = append(reasons, "package_name_mismatch")
	}
	switch {
	case invalidNonce:
		reasons = append(reasons, "nonce_invalid")
	case expectedNonce != "" && v.RequestDetails.Nonce != expectedNonce:
		reasons = append(reasons, "nonce_mismatch")
	}
	if got := v.AppIntegrity.AppRecognitionVerdict; got != "PLAY_RECOGNIZED" {
		reasons = append(reasons, "app_"+cmp.Or(got, "unknown"))
	}
	if !slices.Contains(v.DeviceIntegrity.DeviceRecognitionVerdict, "MEETS_DEVICE_INTEGRITY") {
		reasons = append(reasons, "device_integrity_failed")
	}
	return reasons
}
