package parity

import (
	"encoding/base64"
	"encoding/json/v2"
	"net/http"
	"regexp"
)

var challengeKey = regexp.MustCompile("^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")
var recoveryPattern = regexp.MustCompile(`^([0-9A-HJKMNP-TV-Z]{4}-){7}[0-9A-HJKMNP-TV-Z]{4}$`)
var bindingPattern = regexp.MustCompile("^[0-9a-f]{48}$")

// Validate the dynamic fields before comparing the rest of the response.
// The original JSON remains available for subsequent local requests.
func identityResponse(res *http.Response, body []byte, kind string) ([]byte, string, bool) {
	var obj map[string]any
	if json.Unmarshal(body, &obj, ExactNumbers) != nil {
		return nil, "", false
	}
	field := "nonce"
	size := 24
	switch kind {
	case "google", "apple":
		field = "state"
		binding, _ := obj["bindingToken"].(string)
		cookie, err := http.ParseSetCookie(res.Header.Get("Set-Cookie"))
		if !bindingPattern.MatchString(binding) || err != nil || cookie.Name != kind+"_oauth_txn" || cookie.Value != binding || !cookie.HttpOnly {
			return nil, "", false
		}
		obj["bindingToken"] = "[binding]"
		if kind == "apple" {
			nonce, _ := obj["nonce"].(string)
			if !opaqueSize(nonce, 24) || nonce == obj["state"] {
				return nil, "", false
			}
			obj["nonce"] = "[nonce]"
		}
	case "challenge":
		key, _ := obj["key"].(string)
		if !challengeKey.MatchString(key) {
			return nil, "", false
		}
		obj["key"] = "[key]"
		field, size = "challenge", 18
	case "recovery-codes":
		codes, _ := obj["codes"].([]any)
		if len(codes) != 10 {
			return nil, "", false
		}
		seen := map[string]bool{}
		var first string
		for i, item := range codes {
			code, _ := item.(string)
			if seen[code] || !recoveryPattern.MatchString(code) {
				return nil, "", false
			}
			if i == 0 {
				first = code
			}
			seen[code] = true
			codes[i] = "[code]"
		}
		filtered, err := json.Marshal(obj)
		return filtered, first, err == nil
	case "recovery-session":
		cookie, err := http.ParseSetCookie(res.Header.Get("Set-Cookie"))
		if err != nil || cookie.Name != "recoveryToken" || !cookie.HttpOnly || cookie.Path != "/api/auth/recovery" ||
			cookie.SameSite != http.SameSiteStrictMode || cookie.MaxAge != 600 || !opaqueSize(cookie.Value, 32) {
			return nil, "", false
		}
		return body, cookie.Value, true
	case "notice":
		field, size = "token", 32
	case "ticket":
		field, size = "ticket", 32
	case "nonce":
	default:
		return nil, "", false
	}
	value, _ := obj[field].(string)
	if (kind == "notice" && !validOpaque(value, "ap_notice_")) || (kind != "notice" && !opaqueSize(value, size)) {
		return nil, "", false
	}
	obj[field] = "[issued]"
	filtered, err := json.Marshal(obj)
	return filtered, value, err == nil
}

func opaqueSize(value string, size int) bool {
	if len(value) != base64.RawURLEncoding.EncodedLen(size) {
		return false
	}
	buf, err := base64.RawURLEncoding.Strict().DecodeString(value)
	return err == nil && len(buf) == size
}
