package keyring

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

const openBaoTimeout = 10 * time.Second

var transitKeyName = regexp.MustCompile(`^[A-Za-z0-9_-]{1,128}$`)

// RootKEKProviderError 對應 RootKekProviderError。文字不含權杖、root KEK 或回應內容，可以直接顯示。
type RootKEKProviderError string

func (e RootKEKProviderError) Error() string { return string(e) }

func providerError(format string, args ...any) error {
	return RootKEKProviderError(fmt.Sprintf(format, args...))
}

func (d *DB) usesOpenBao() bool {
	return strings.ToLower(trim(d.o.Env.Get("KEYRING_ROOT_KEK_PROVIDER"))) == "openbao"
}

type openBao struct{ addr, token, key string }

func (d *DB) openBaoConfig() (openBao, error) {
	c := openBao{
		addr:  strings.TrimRight(trim(d.o.Env.Get("OPENBAO_ADDR")), "/"),
		token: trim(d.o.Env.Get("OPENBAO_TOKEN")),
		key:   trim(d.o.Env.Get("OPENBAO_TRANSIT_KEY")),
	}
	if c.key == "" {
		c.key = "assetpilot-root-kek"
	}
	switch {
	case c.addr == "":
		return c, providerError("KEYRING_ROOT_KEK_PROVIDER=openbao 需要設定 OPENBAO_ADDR")
	case c.token == "":
		return c, providerError("KEYRING_ROOT_KEK_PROVIDER=openbao 需要設定 OPENBAO_TOKEN")
	case !transitKeyName.MatchString(c.key):
		return c, providerError("OPENBAO_TRANSIT_KEY 僅可包含字母、數字、- 與 _")
	}
	return c, nil
}

type transitData struct {
	Plaintext  string `json:"plaintext"`
	Ciphertext string `json:"ciphertext"`
}

// request 對應 transitRequest。和 Node 一樣不自動重試，10 秒內要讀完回應。
func (d *DB) request(ctx context.Context, c openBao, method, path string, body any) (transitData, error) {
	var none transitData
	call, cancel := context.WithTimeout(ctx, d.timeout)
	defer cancel()
	payload := []byte{}
	if body != nil {
		var err error
		if payload, err = json.Marshal(body); err != nil {
			return none, err
		}
	}
	req, err := http.NewRequestWithContext(call, method, c.addr+"/v1/"+path, bytes.NewReader(payload))
	if err != nil {
		return none, providerError("無法連線至 OpenBao：OPENBAO_ADDR 格式錯誤") // 原本的錯誤會帶出整個網址
	}
	req.Header.Set("X-Vault-Token", c.token)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	res, err := d.o.HTTP.Do(req)
	if err != nil {
		return none, d.connectionError(err, c)
	}
	defer func() { _ = res.Body.Close() }()
	text, err := io.ReadAll(res.Body)
	if err != nil {
		return none, d.connectionError(err, c)
	}
	var reply struct {
		Data   transitData `json:"data"`
		Errors []string    `json:"errors"`
	}
	if len(text) > 0 && json.Unmarshal(text, &reply) != nil {
		return none, providerError("OpenBao 回應格式錯誤（HTTP %d）", res.StatusCode)
	}
	if res.StatusCode < 200 || res.StatusCode > 299 {
		detail := ""
		if len(reply.Errors) > 0 {
			detail = "：" + c.hide(strings.Join(reply.Errors, "; "))
		}
		return none, providerError("OpenBao 要求失敗（HTTP %d）%s", res.StatusCode, detail)
	}
	return reply.Data, nil
}

func (d *DB) connectionError(err error, c openBao) error {
	if errors.Is(err, context.DeadlineExceeded) {
		return providerError("連線 OpenBao 逾時（%dms）", d.timeout.Milliseconds())
	}
	var u *url.Error
	if errors.As(err, &u) {
		err = u.Err // 外層會帶出網址
	}
	return providerError("無法連線至 OpenBao：%s", c.hide(err.Error()))
}

func (c openBao) hide(s string) string { return strings.ReplaceAll(s, c.token, "[已隱藏]") }

func rootFromOpenBao(encoded string) ([]byte, error) {
	root, ok := decodeExact(base64.StdEncoding, encoded)
	if !ok || len(root) != keyBytes {
		return nil, providerError("OpenBao 回傳的 root KEK 材料必須恰好 %d bytes", keyBytes)
	}
	return root, nil
}

func (d *DB) decryptRoot(ctx context.Context, c openBao, wrapped string) ([]byte, error) {
	data, err := d.request(ctx, c, http.MethodPost, "transit/decrypt/"+c.key, map[string]string{"ciphertext": wrapped})
	if err != nil {
		return nil, err
	}
	if data.Plaintext == "" {
		return nil, providerError("OpenBao decrypt 回應缺少 plaintext")
	}
	return rootFromOpenBao(data.Plaintext)
}

func (d *DB) storedRoot(ctx context.Context) (dbq.KeyringRootKEKRow, error) {
	row, err := d.q.KeyringRootKEK(ctx)
	if errors.Is(err, pgx.ErrNoRows) {
		return dbq.KeyringRootKEKRow{}, nil
	}
	return row, err
}

// resolveRootKEK 對應 resolveRootKek，每個程序只解一次。呼叫前要先取得 beginSetup。
func (d *DB) resolveRootKEK(ctx context.Context) error {
	if !d.usesOpenBao() {
		return nil
	}
	if root, _ := d.rootKEK(); root != nil {
		return nil
	}
	c, err := d.openBaoConfig()
	if err != nil {
		return err
	}
	stored, err := d.storedRoot(ctx)
	if err != nil {
		return err
	}
	var root []byte
	switch {
	case stored.RootKekWrapped != "":
		root, err = d.decryptRoot(ctx, c, stored.RootKekWrapped)
	case stored.InUse:
		// Node 會先建立並存下新的 root KEK，接著因為解不開既有金鑰而停止啟動。
		// 這裡直接停止，不留下無用的新金鑰。
		return providerError("資料庫已有使用中的金鑰，但沒有 OpenBao 包裝的 root KEK；不會自動產生新的，請檢查 KEYRING_ROOT_KEK_PROVIDER")
	default:
		root, err = d.createRoot(ctx, c)
	}
	if err != nil {
		return err
	}
	if d.o.Env.Get("KEYRING_ROOT_KEK") != "" {
		d.o.Log.WarnContext(ctx, "[keyring] KEYRING_ROOT_KEK_PROVIDER=openbao；忽略環境變數中既有的 KEYRING_ROOT_KEK，改用 OpenBao 解析的值。")
	}
	d.mu.Lock()
	d.baoRoot = root
	d.mu.Unlock()
	return nil
}

// createRoot 請 OpenBao 產生 root KEK，資料庫只存密文。
func (d *DB) createRoot(ctx context.Context, c openBao) ([]byte, error) {
	created, err := d.request(ctx, c, http.MethodPost, "transit/datakey/plaintext/"+c.key, map[string]int{"bits": 256})
	if err != nil {
		return nil, err
	}
	if created.Plaintext == "" || created.Ciphertext == "" {
		return nil, providerError("OpenBao datakey 回應缺少必要欄位")
	}
	root, err := rootFromOpenBao(created.Plaintext)
	if err != nil {
		return nil, err
	}
	saved, err := d.q.KeyringStoreRootKEK(ctx, dbq.KeyringStoreRootKEKParams{Wrapped: created.Ciphertext, Now: d.o.Now().UnixMilli()})
	if err != nil || saved == 1 {
		return root, err
	}
	// 另一個程序先存好了。丟掉自己這把，改用已存的，所有程序才會是同一把。
	clear(root)
	winner, err := d.storedRoot(ctx)
	if err != nil {
		return nil, err
	}
	if winner.RootKekWrapped == "" {
		return nil, providerError("無法建立或讀取 OpenBao 包裝的 root KEK")
	}
	return d.decryptRoot(ctx, c, winner.RootKekWrapped)
}

// TestOpenBao 對應 testOpenBaoConnection，不讀寫已存的 root KEK。
func (d *DB) TestOpenBao(ctx context.Context) error {
	c, err := d.openBaoConfig()
	if err != nil {
		return err
	}
	_, err = d.request(ctx, c, http.MethodGet, "sys/health?standbyok=true&perfstandbyok=true", nil)
	return err
}

// RewrapResult 對應 RootKekRewrapResult。
type RewrapResult struct {
	Rewrapped bool
	Message   string
}

// RewrapRootKEK 對應 rewrapStoredRootKek：把密文換成 OpenBao 最新的金鑰版本，root KEK 本身不變。
func (d *DB) RewrapRootKEK(ctx context.Context) (RewrapResult, error) {
	var none RewrapResult
	if !d.usesOpenBao() {
		return none, providerError("KEYRING_ROOT_KEK_PROVIDER 不是 openbao；沒有需要 rewrap 的資料")
	}
	c, err := d.openBaoConfig()
	if err != nil {
		return none, err
	}
	stored, err := d.storedRoot(ctx)
	if err != nil {
		return none, err
	}
	if stored.RootKekWrapped == "" {
		return none, providerError("尚未透過 OpenBao 建立 root KEK，無法 rewrap")
	}
	next, err := d.request(ctx, c, http.MethodPost, "transit/rewrap/"+c.key, map[string]string{"ciphertext": stored.RootKekWrapped})
	if err != nil {
		return none, err
	}
	switch next.Ciphertext {
	case "":
		return none, providerError("OpenBao rewrap 回應缺少 ciphertext")
	case stored.RootKekWrapped:
		return RewrapResult{Message: "已是 OpenBao 最新金鑰版本，無需更新"}, nil
	}
	n, err := d.q.KeyringRewrapRootKEK(ctx, dbq.KeyringRewrapRootKEKParams{
		Next: next.Ciphertext, Now: d.o.Now().UnixMilli(), Current: stored.RootKekWrapped,
	})
	if err != nil {
		return none, err
	}
	if n != 1 {
		return none, providerError("root KEK 已被其他程序同時更新，請重試")
	}
	return RewrapResult{Rewrapped: true, Message: "已將 root KEK 更新為 OpenBao 最新金鑰版本"}, nil
}

// RootKEKStatus 對應 RootKekProviderStatus。
type RootKEKStatus struct {
	Provider   string // env 或 openbao
	Configured bool
	Wrapped    bool
	UpdatedAt  int64
}

// RootKEKStatus 對應 getRootKekProviderStatus。
func (d *DB) RootKEKStatus(ctx context.Context) (RootKEKStatus, error) {
	stored, err := d.storedRoot(ctx)
	if err != nil {
		return RootKEKStatus{}, err
	}
	s := RootKEKStatus{Provider: "env", Configured: true, Wrapped: stored.RootKekWrapped != "", UpdatedAt: stored.RootKekUpdatedAt}
	if d.usesOpenBao() {
		s.Provider = "openbao"
		s.Configured = d.o.Env.Get("OPENBAO_ADDR") != "" && d.o.Env.Get("OPENBAO_TOKEN") != ""
	}
	return s, nil
}
