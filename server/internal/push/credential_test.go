package push

import (
	"bytes"
	"encoding/base64"
	"log/slog"
	"strings"
	"testing"
)

// 設定寫錯時只停用那一個平台，錯誤訊息要說得出改哪裡，也不能帶出金鑰。
func TestPhoneSettings(t *testing.T) {
	for _, c := range []struct{ name, key, value string }{
		{"不是 JSON", "FCM_SERVICE_ACCOUNT", "synthetic-secret"},
		{"Base64 裡不是 JSON", "FCM_SERVICE_ACCOUNT", base64.StdEncoding.EncodeToString([]byte("synthetic-secret"))},
		{"Base64 裡不是 p8", "APNS_KEY", base64.StdEncoding.EncodeToString([]byte("synthetic-secret"))},
		{"缺私鑰", "FCM_SERVICE_ACCOUNT", `{"project_id":"asset-test","client_email":"a@b.c","private_key":"synthetic-secret"}`},
		{"專案代號夾帶路徑", "FCM_SERVICE_ACCOUNT", account("a/../../b")},
		{"只設定一半", "FCM_APP_ID", ""},
		{"填成 iOS 的 App ID", "FCM_APP_ID", "1:123:ios:abc"},
		{"缺 API Key", "FCM_API_KEY", ""},
		{"不是 p8", "APNS_KEY", "synthetic-secret"},
		{"Key ID 不對", "APNS_KEY_ID", "abc"},
		{"Bundle ID 不對", "APNS_TOPIC", "com example"},
	} {
		env := phoneEnv()
		env[c.key] = c.value
		var logs bytes.Buffer
		d := deps(nil, env)
		d.Log = slog.New(slog.NewTextHandler(&logs, nil))
		s, broken := New(d), strings.HasPrefix(c.key, "FCM")
		if (s.fcm == nil) != broken || (s.apns == nil) == broken {
			t.Errorf("%s：fcm %v，apns %v", c.name, s.fcm != nil, s.apns != nil)
		}
		if text := logs.String(); !strings.Contains(text, c.key) || strings.Contains(text, "synthetic-secret") || strings.Contains(text, c.value) && len(c.value) > 20 {
			t.Errorf("%s 的紀錄是 %s", c.name, text)
		}
	}
	if s := New(deps(nil, nil)); len(s.phones()) != 0 {
		t.Error("沒有設定時不該啟用")
	}
}

// 憑證檔貼進環境變數時常見的樣子都要看得懂。
func TestCredentialForms(t *testing.T) {
	json, pem := account("asset-test"), pkcs8(appleKey)
	wrap := func(text, newline string) string { // base64 指令每 76 字換一行
		text = base64.StdEncoding.EncodeToString([]byte(text))
		var lines []string
		for len(text) > 76 {
			lines, text = append(lines, text[:76]), text[76:]
		}
		return strings.Join(append(lines, text), newline) + newline
	}
	for name, form := range map[string]func(string) string{
		"原本的內容":             func(s string) string { return s },
		"單引號":               func(s string) string { return " '" + s + "' " },
		"雙引號":               func(s string) string { return `"` + s + `"` + "\n" },
		"Base64":            func(s string) string { return base64.StdEncoding.EncodeToString([]byte(s)) },
		"Base64 沒有補齊":       func(s string) string { return base64.RawStdEncoding.EncodeToString([]byte(s)) },
		"Base64 有引號":        func(s string) string { return `"` + base64.StdEncoding.EncodeToString([]byte(s)) + `"` },
		"Base64 換行":         func(s string) string { return wrap(s, "\n") },
		"Base64 Windows 換行": func(s string) string { return wrap(s, "\r\n") },
		"Base64 換行寫成文字":     func(s string) string { return wrap(s, `\n`) },
		"Base64 有 BOM":      func(s string) string { return base64.StdEncoding.EncodeToString([]byte("\ufeff" + s)) },
	} {
		env := phoneEnv()
		env["FCM_SERVICE_ACCOUNT"], env["APNS_KEY"] = form(json), form(pem)
		s := New(deps(nil, env))
		if s.fcm == nil || s.fcm.client.ProjectID != "asset-test" || !s.fcm.key.Equal(googleKey) {
			t.Errorf("%s：看不懂 FCM_SERVICE_ACCOUNT", name)
		}
		if s.apns == nil || !s.apns.key.Equal(appleKey) {
			t.Errorf("%s：看不懂 APNS_KEY", name)
		}
	}
	for name, value := range map[string]string{
		"換行寫成文字": strings.ReplaceAll(pem, "\n", `\n`), "換行寫成文字，有引號": `"` + strings.ReplaceAll(pem, "\n", `\r\n`) + `"`,
	} {
		env := phoneEnv()
		env["APNS_KEY"] = value
		if s := New(deps(nil, env)); s.apns == nil || !s.apns.key.Equal(appleKey) {
			t.Errorf("%s：看不懂 APNS_KEY", name)
		}
	}
}
