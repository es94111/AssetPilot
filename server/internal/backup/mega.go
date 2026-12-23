package backup

import (
	"cmp"
	"context"
	"errors"
	"io"
	"net/http"
	"regexp"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/objectstore"
)

// megaStorage 是 objectstore 裡用到的部分，測試時換成替身。
type megaStorage interface {
	CheckEndpoint(ctx context.Context, endpoint string) error
	UploadMegaBackup(ctx context.Context, body []byte, filename string) (objectstore.Uploaded, error)
}

func megaStorageFrom(d *core.Deps) megaStorage { return objectstore.From(d) }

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
	saved, err := h.storage.UploadMegaBackup(context.WithoutCancel(r.Context()), body, name)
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
	if len(updates) == 0 {
		return nil, httpapi.Reject(http.StatusBadRequest, "未提供任何欄位")
	}
	if endpoint := updates["MEGA_S4_ENDPOINT"]; endpoint != "" {
		if !httpScheme.MatchString(endpoint) {
			endpoint = "https://" + endpoint
		}
		if err := h.storage.CheckEndpoint(r.Context(), endpoint); err != nil {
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
