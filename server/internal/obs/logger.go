package obs

import (
	"bytes"
	"encoding/json"
	"io"
	"log/slog"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// levels 是 pino 的層級名稱，區分大小寫。
var levels = map[string]slog.Level{
	"trace": slog.LevelDebug - 4,
	"debug": slog.LevelDebug,
	"info":  slog.LevelInfo,
	"warn":  slog.LevelWarn,
	"error": slog.LevelError,
	"fatal": slog.LevelError + 4,
	// 高於所有會用到的層級，等於不輸出。
	"silent": slog.LevelError + 100,
}

// NewLogger 對應 lib/logger.ts，每筆紀錄輸出一行 JSON，層級由 LOG_LEVEL 決定，預設 info。
//
// 訊息、錯誤和所有欄位在輸出前都會遮蔽。欄位名稱像密碼或權杖時，整個值都不輸出。
func NewLogger(env config.Env, w io.Writer) *slog.Logger {
	name := env.Get("LOG_LEVEL")
	level, known := levels[name]
	log := slog.New(slog.NewJSONHandler(w, &slog.HandlerOptions{Level: level, ReplaceAttr: scrubAttr}))
	if name != "" && !known {
		log.Warn("LOG_LEVEL 不是可用的層級，改用 info", "value", name)
	}
	return log
}

func scrubAttr(groups []string, a slog.Attr) slog.Attr {
	hidden := secretName.MatchString(a.Key)
	for _, group := range groups {
		hidden = hidden || secretName.MatchString(group)
	}
	switch a.Value.Kind() {
	case slog.KindString:
		if hidden {
			return slog.String(a.Key, redacted)
		}
		return slog.String(a.Key, Scrub(a.Value.String()))
	case slog.KindAny:
		if hidden {
			return slog.String(a.Key, redacted)
		}
		return slog.Any(a.Key, scrubAny(a.Value.Any()))
	}
	// 數字、布林值與時間不會是密碼或權杖，例如 tokenVersion。
	return a
}

// scrubAny 先轉成 JSON 再逐欄遮蔽，結構、map 與 http.Header 才不會繞過檢查。
func scrubAny(v any) any {
	switch x := v.(type) {
	case nil, slog.Level: // 層級是每筆紀錄的固定欄位
		return v
	case *slog.Source:
		return v
	case error:
		return Scrub(x.Error())
	case []byte:
		return Scrub(string(x))
	}
	b, err := json.Marshal(v)
	if err != nil {
		return "無法輸出的內容"
	}
	decoder := json.NewDecoder(bytes.NewReader(b))
	decoder.UseNumber()
	var plain any
	if decoder.Decode(&plain) != nil {
		return "無法輸出的內容"
	}
	return scrubJSON(plain)
}

func scrubJSON(v any) any {
	switch x := v.(type) {
	case string:
		return Scrub(x)
	case []any:
		for i := range x {
			x[i] = scrubJSON(x[i])
		}
	case map[string]any:
		for key, value := range x {
			switch value.(type) {
			case nil, bool, json.Number:
				continue
			}
			if secretName.MatchString(key) {
				x[key] = redacted
			} else {
				x[key] = scrubJSON(value)
			}
		}
	}
	return v
}
