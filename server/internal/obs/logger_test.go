package obs

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// hush 是合成的機敏內容，任何輸出都不可以出現。
const hush = "hush-7Kq"

func assertClean(t *testing.T, name, out string) {
	t.Helper()
	if strings.Contains(strings.ToLower(out), strings.ToLower(hush)) {
		t.Errorf("%s 沒有遮蔽：%s", name, out)
	}
}

func TestScrub(t *testing.T) {
	parseError := func(raw string) string {
		_, err := url.Parse(raw)
		if err == nil {
			t.Fatalf("%q 應無法解析", raw)
		}
		return err.Error()
	}
	for name, text := range map[string]string{
		"連線字串":          "failed: postgres://user:" + hush + "@db.example:5432/app?sslmode=require timeout",
		"大寫":            "POSTGRESQL://user:" + hush + "@db/app",
		"密碼含空白與引號":      `dial "postgresql://user:a b" ` + hush + `@db/app" failed`,
		"密碼含 @":         "postgres://user:p@" + hush + "@db/app",
		"網址解析錯誤":        parseError("postgres://user:" + hush + "#x@db.example/app"),
		"主機解析錯誤":        parseError("postgres://user:a b" + hush + "@db.example/app"),
		"libpq 寫法":      "host=db user=app password=" + hush + " dbname=x",
		"libpq 引號":      "host=db password='a " + hush + "' dbname=x",
		"redis":         "redis://:" + hush + "@cache:6379",
		"網址帳密":          "GET https://user:" + hush + "@example.com/path",
		"Bearer":        "sent Bearer " + hush,
		"Bearer 與定位字元":  "Bearer\t" + hush,
		"單獨編碼的參數":       "invite%3D" + hush,
		"Authorization": "Authorization: Basic " + hush + "==",
		"Cookie":        "Cookie: theme=dark; authToken=" + hush + "; other=1",
		"標頭 map":        fmt.Sprint(http.Header{"Cookie": {"a=" + hush}}),
		"JSON 標頭":       `{"cookie":"a=` + hush + `"}`,
		"JWT":           "token eyJhbGciOi.eyJ1c2VyIjoi." + hush,
		"API 權杖":        "bad token ap_api_0123456789abcdef" + hush,
		"MCP 權杖":        "ap_mcp_oauth_access_0123456789" + hush,
		"JSON 欄位":       `{"accessToken":"a ` + hush + `","x":1}`,
		"跳脫的 JSON":      `body "{\"client_secret\":\"` + hush + `\"}"`,
		"環境變數":          "JWT_SECRET=" + hush + " API_TOKEN_ENCRYPTION_KEY=" + hush,
		"查詢字串":          "/callback?code=" + hush + "&state=" + hush,
		"邀請連結":          "/settings/ledgers?invite=" + hush,
		"編碼過的網址":        "next=%2Fx%3Ftoken%3D" + hush + "%26page%3D2",
		"編碼過的邀請":        "returnTo=%2Fsettings%2Fledgers%3Finvite%3D" + hush,
		"中文冒號":          "token：" + hush,
	} {
		assertClean(t, name, Scrub(text))
	}
	// 一般訊息要保持原樣，紀錄才有用。
	for _, text := range []string{
		"伺服器已啟動", "GET /api/accounts/123 200", "連不上 127.0.0.1:5432: connection refused",
		"ERROR: duplicate key value violates unique constraint \"users_pkey\" (SQLSTATE 23505)", "https://asset.example.com/path?page=2",
	} {
		if got := Scrub(text); got != text {
			t.Errorf("不該改寫 %q，得到 %q", text, got)
		}
	}
}

type leaky struct {
	Password string `json:"password"`
	Nested   struct {
		URL string `json:"url"`
	} `json:"nested"`
	Count int `json:"tokenCount"`
}

type leakyValuer struct{}

func (leakyValuer) LogValue() slog.Value { return slog.StringValue("Bearer " + hush) }

func TestLoggerRedactsEverything(t *testing.T) {
	var out bytes.Buffer
	log := NewLogger(config.FromMap(nil), &out)
	dsn := "postgres://user:" + hush + "@db/app"
	value := leaky{Password: hush, Count: 3}
	value.Nested.URL = dsn
	log.With("cookie", hush).WithGroup("request").Error("連線失敗 "+dsn,
		"err", fmt.Errorf("外層: %w", errors.New("連線 "+dsn)),
		"Authorization", hush, "database_url", hush, "headers", http.Header{"Set-Cookie": {hush}, "Accept": {"json"}},
		"body", value, "raw", []byte("password="+hush), "json", json.RawMessage(`{"token":"`+hush+`"}`),
		slog.Group("secrets", "a", hush, "b", []string{hush}), "valuer", leakyValuer{}, "tokenVersion", 3, "path", "/api/x")
	assertClean(t, "紀錄", out.String())
	var line struct {
		Level   string `json:"level"`
		Msg     string `json:"msg"`
		Request struct {
			TokenVersion int            `json:"tokenVersion"`
			Path         string         `json:"path"`
			Err          string         `json:"err"`
			Headers      map[string]any `json:"headers"`
			Body         leaky          `json:"body"`
		} `json:"request"`
	}
	if err := json.Unmarshal(out.Bytes(), &line); err != nil {
		t.Fatalf("不是單行 JSON：%v %s", err, out.String())
	}
	if line.Level != "ERROR" || !strings.HasPrefix(line.Msg, "連線失敗 ") || line.Request.TokenVersion != 3 || line.Request.Path != "/api/x" ||
		line.Request.Body.Count != 3 || line.Request.Headers["Accept"] == nil || !strings.HasPrefix(line.Request.Err, "外層: 連線 ") {
		t.Errorf("一般欄位應保留：%s", out.String())
	}
}

func TestLogLevel(t *testing.T) {
	for level, want := range map[string]int{"": 3, "trace": 4, "debug": 4, "info": 3, "warn": 2, "error": 1, "silent": 0} {
		var out bytes.Buffer
		log := NewLogger(config.FromMap(map[string]string{"LOG_LEVEL": level}), &out)
		log.Debug("a")
		log.Info("b")
		log.Warn("c")
		log.Error("d")
		if got := strings.Count(out.String(), "\n"); got != want {
			t.Errorf("LOG_LEVEL=%q 輸出 %d 行，應為 %d 行", level, got, want)
		}
	}
	var out bytes.Buffer
	NewLogger(config.FromMap(map[string]string{"LOG_LEVEL": "INFO"}), &out)
	if !strings.Contains(out.String(), "LOG_LEVEL") {
		t.Error("無效的層級應提出警告")
	}
}
