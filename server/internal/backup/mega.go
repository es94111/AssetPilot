package backup

import (
	"cmp"
	"context"
	"errors"
	"io"
	"net/http"
	"regexp"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/objectstore"
)

func (h handlers) megaStatus(*http.Request, auth.Identity) (*httpapi.Response, error) {
	resp, err := httpapi.JSON(http.StatusOK, objectstore.MegaStatus(h.d.Env))
	if err != nil {
		return nil, err
	}
	resp.Header.Set("Cache-Control", "no-store, max-age=0")
	return resp, nil
}

type megaAudit struct {
	ByteSize  int64  `json:"byteSize"`
	Filename  string `json:"filename"`
	Bucket    string `json:"bucket"`
	ObjectKey string `json:"object_key"`
	Endpoint  string `json:"endpoint"`
	Region    string `json:"region"`
	Format    string `json:"format"`
}

type megaResult struct {
	OK       bool   `json:"ok"`
	Filename string `json:"filename"`
	objectstore.Uploaded
}

func (h handlers) megaBackup(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	resp, err := h.uploadMega(r, id)
	var input *InputError
	switch {
	case err == nil:
		return resp, nil
	case errors.As(err, &input):
		return input.Response(), nil
	}
	h.d.Log.Error("無法完成 MEGA S4 加密備份", "event", "database_backup_mega_s4_failed", "err", err)
	h.d.Audit.SensitiveAction(r, id, "mega_s4_backup", "failed", map[string]string{"failure_reason": "mega_s4_backup_failed"})
	return noStore(500, map[string]any{"error": "無法完成 MEGA S4 加密備份。", "code": "backup_failed"}), nil
}

func (h handlers) uploadMega(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	phrase, err := readPassphrase(r)
	if err != nil {
		return nil, err
	}
	if status := objectstore.MegaStatus(h.d.Env); !status.Configured {
		return noStore(400, map[string]any{"error": "MEGA S4 尚未設定", "missing": status.Missing}), nil
	}
	f, size, err := h.encryptedFile(r.Context(), phrase)
	if err != nil {
		return nil, err
	}
	defer func() { _ = f.Close() }()
	// 簽章要先算完整份內容的雜湊，上傳的介面收整份密文。
	body := make([]byte, size)
	if _, err := io.ReadFull(f, body); err != nil {
		return nil, err
	}
	name := archiveName("assetpilot-backup", h.d.Now())
	// 已經開始上傳就做完並留下稽核，使用者離開頁面也一樣。
	saved, err := objectstore.From(h.d).UploadMegaBackup(context.WithoutCancel(r.Context()), body, name)
	if err != nil {
		return nil, err
	}
	h.d.Audit.SensitiveAction(r, id, "mega_s4_backup", "success",
		megaAudit{saved.ByteSize, name, saved.Bucket, saved.Key, saved.Endpoint, saved.Region, "apb"})
	return noStore(200, megaResult{true, name, saved}), nil
}

var (
	megaFields = [][2]string{
		{"bucket", "MEGA_S4_BUCKET"}, {"region", "MEGA_S4_REGION"}, {"endpoint", "MEGA_S4_ENDPOINT"}, {"prefix", "MEGA_S4_PREFIX"},
		{"accessKeyId", "MEGA_S4_ACCESS_KEY_ID"}, {"secretAccessKey", "MEGA_S4_SECRET_ACCESS_KEY"},
	}
	httpScheme = regexp.MustCompile(`(?i)^https?://`)
)

type megaSettingsAudit struct {
	Bucket   *string `json:"bucket,omitzero"`
	Region   *string `json:"region,omitzero"`
	Endpoint *string `json:"endpoint,omitzero"`
}

func (h handlers) megaSettings(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, 1<<20)
	updates := map[string]string{}
	for _, f := range megaFields {
		if v := body[f[0]]; v != nil {
			updates[f[1]] = jsin.Trim(text(v))
		}
	}
	// 設定逐行寫進 ENV_PATH，值裡有換行就能多寫一行，例如換掉 JWT_SECRET。
	for _, v := range updates {
		if strings.ContainsFunc(v, func(r rune) bool { return r < ' ' || r == 0x7f || r == 0x2028 || r == 0x2029 }) {
			return nil, httpapi.Reject(http.StatusBadRequest, "設定不能包含換行或控制字元")
		}
	}
	if len(updates) == 0 {
		return nil, httpapi.Reject(http.StatusBadRequest, "未提供任何欄位")
	}
	if h.movesMega(updates) {
		if err := confirm(h.d, r, id); err != nil {
			return nil, err
		}
	}
	if endpoint := updates["MEGA_S4_ENDPOINT"]; endpoint != "" {
		if !httpScheme.MatchString(endpoint) {
			endpoint = "https://" + endpoint
		}
		if err := objectstore.From(h.d).CheckEndpoint(r.Context(), endpoint); err != nil {
			return nil, httpapi.Reject(http.StatusBadRequest, cmp.Or(err.Error(), "S3 endpoint 驗證失敗"))
		}
	}
	if err := config.WriteEnvVars(h.d.Env, updates); err != nil {
		return nil, err
	}
	given := func(name string) *string {
		if v, ok := updates[name]; ok {
			return &v
		}
		return nil
	}
	h.d.Audit.SensitiveAction(r, id, "mega_s4_config_update", "success",
		megaSettingsAudit{given("MEGA_S4_BUCKET"), given("MEGA_S4_REGION"), given("MEGA_S4_ENDPOINT")})
	return h.megaStatus(r, id)
}

// movesMega 表示備份會送到別的地方：換成自己的儲存桶再按備份，等於整庫匯出，所以要先確認身分。
// 只改前綴，或位置和現在相同時不用。憑證不比較內容，有送就要確認，才不會變成猜測憑證的方法。
func (h handlers) movesMega(updates map[string]string) bool {
	for _, name := range []string{"MEGA_S4_ACCESS_KEY_ID", "MEGA_S4_SECRET_ACCESS_KEY"} {
		if _, given := updates[name]; given {
			return true
		}
	}
	now := objectstore.MegaStatus(h.d.Env) // 沒有設定的項目是實際使用的預設值，畫面會原樣送回來
	for name, used := range map[string]string{"MEGA_S4_BUCKET": now.Bucket, "MEGA_S4_REGION": now.Region, "MEGA_S4_ENDPOINT": now.Endpoint} {
		if v, given := updates[name]; given && v != jsin.Trim(h.d.Env.Get(name)) && v != used {
			return true
		}
	}
	return false
}

// text 對應 String(value)。jsin.String 是 String(value || "")，false 和 0 的結果不同。
func text(v any) string {
	switch v {
	case false:
		return "false"
	case 0.0:
		return "0"
	}
	return jsin.String(v)
}
