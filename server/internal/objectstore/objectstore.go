// Package objectstore 存取 S3 相容的物件儲存，對應 lib/s3Storage.ts 與 lib/megaS4.ts。
//
// 端點可以由管理員填寫，所以每次建立連線都會先查出網域的所有位址，全部通過檢查才直接
// 連到其中一個。檢查和連線用的是同一次查詢結果，網域之後改指向內網也沒有用。
//
// 其他套件的測試不能連外網。把 core.Deps.HTTP 的 Transport 換成實作 Simulator 的替身，
// 就會由替身回應請求，也不查網域。
package objectstore

import (
	"context"
	"errors"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
)

var errPending = errors.New("尚未完成")

// Config 對應 S3StorageConfig。
type Config struct {
	AccessKeyID     string
	SecretAccessKey string
	Endpoint        string
	Region          string
	Bucket          string
	Prefix          string
}

// Defaults 是環境變數沒有設定時的值。
type Defaults struct{ Endpoint, Region, Bucket, Prefix string }

// Status 對應 S3ConfigStatus 與 MegaS4ConfigStatus，不含金鑰，可以直接當成回應。
type Status struct {
	Configured bool     `json:"configured"`
	Missing    []string `json:"missing"`
	Endpoint   string   `json:"endpoint"`
	Region     string   `json:"region"`
	Bucket     string   `json:"bucket"`
	Prefix     string   `json:"prefix"`
}

// Uploaded 對應 S3ObjectResult 與 MegaS4UploadResult。
type Uploaded struct {
	Bucket   string `json:"bucket"`
	Key      string `json:"key"`
	Endpoint string `json:"endpoint"`
	Region   string `json:"region"`
	ETag     string `json:"etag"`
	ByteSize int64  `json:"byteSize"`
}

// Object 是讀回來的物件。
type Object struct {
	Body        []byte
	ContentType string
}

// ReadError 對應 S3ObjectReadError：儲存服務回覆讀取失敗，Status 是它的 HTTP 狀態碼。
// 連不上、逾時或端點不安全不是這個型別。
type ReadError struct {
	Status  int
	Message string
}

func (e *ReadError) Error() string { return e.Message }

// GetStatus 對應 getS3ConfigStatus。envPrefix 例如 "MEGA_S4"。
func GetStatus(env config.Env, envPrefix string, defaults Defaults) Status { return Status{} }

// GetConfig 對應 getS3Config，缺少設定時回傳錯誤。
func GetConfig(env config.Env, envPrefix string, defaults Defaults) (Config, error) {
	return Config{}, errPending
}

// MegaStatus 對應 getMegaS4ConfigStatus。
func MegaStatus(env config.Env) Status { return Status{} }

// IsMegaEndpoint 對應 isMegaS4Endpoint。
func IsMegaEndpoint(endpoint string) bool { return false }

// JoinKey 對應 joinS3Key。
func JoinKey(prefix, key string) string { return "" }

// Simulator 是測試與雙站比對的替身，它自己回應請求，不會真的建立連線。
// 正式程式的 Transport 一定是 *http.Transport；其他沒有這個標記的型別會被拒絕，
// 免得日後包了一層 Transport 就默默失去位址檢查。
type Simulator interface {
	http.RoundTripper
	SimulatesNetwork()
}

// Client 送出簽章後的請求。每次操作從查網域到讀完回應最多 20 秒，和 Node 相同。
type Client struct{ d *core.Deps }

// From 回傳整個程式共用的 Client。
func From(d *core.Deps) *Client {
	return core.Shared(d, func(d *core.Deps) *Client { return &Client{d: d} })
}

// CheckEndpoint 對應 assertSafeS3Endpoint。儲存設定以前用它檢查管理員填的網址，錯誤文字可以直接顯示。
// 讀寫物件時會自己檢查，不必先呼叫。
func (c *Client) CheckEndpoint(ctx context.Context, endpoint string) error { return errPending }

// Put 對應 putS3Object。
func (c *Client) Put(ctx context.Context, cfg Config, key string, body []byte, contentType string) (Uploaded, error) {
	return Uploaded{}, errPending
}

// Get 對應 getS3Object。儲存服務回覆錯誤時是 *ReadError。
func (c *Client) Get(ctx context.Context, cfg Config, key string) (Object, error) {
	return Object{}, errPending
}

// Delete 對應 deleteS3Object，物件本來就不存在時視為成功。
func (c *Client) Delete(ctx context.Context, cfg Config, key string) error { return errPending }

// UploadMegaBackup 對應 uploadMegaS4Backup。
func (c *Client) UploadMegaBackup(ctx context.Context, body []byte, filename string) (Uploaded, error) {
	return Uploaded{}, errPending
}
