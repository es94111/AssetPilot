package backup

import (
	"context"
	"errors"
	"io"
	"os"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
)

var errPending = errors.New("尚未完成")

// Service 由 From 取得，整個程式共用一份。
type Service struct {
	d    *core.Deps
	wake chan struct{}
}

func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service { return &Service{d: d, wake: make(chan struct{}, 1)} })
}

// SQLSource 提供備份的 SQL。還原會先整份檢查再執行，所以每次呼叫都要從頭讀。
type SQLSource func() (io.ReadCloser, error)

func SQLText(sql string) SQLSource {
	return func() (io.ReadCloser, error) { return io.NopCloser(strings.NewReader(sql)), nil }
}

func SQLFile(path string) SQLSource {
	return func() (io.ReadCloser, error) { return os.Open(path) }
}

// Row 是匯出中的一列。Values 依 Columns 的順序，是 PostgreSQL 的文字格式，nil 代表 NULL。
type Row struct {
	Table   string
	Columns []string
	Values  [][]byte
}

// Set 換掉一個欄位的值，沒有這個欄位時不做任何事。數字也用文字，例如 "0"。
func (r *Row) Set(column, value string) {
	for i, name := range r.Columns {
		if name == column {
			r.Values[i] = []byte(value)
		}
	}
}

// SQLOptions 對應 PostgresBackupOptions。
type SQLOptions struct {
	// TransformRow 可以改掉要寫出的值，回傳 false 就略過這一列。Values 只在這次呼叫內有效。
	TransformRow func(*Row) bool
	// LimitSize 對應 limitToRestorableSize，超過還原的上限時回傳 *LimitError。
	LimitSize bool
}

// CreateSQL 對應 createPostgresBackupSql，邊讀資料庫邊寫到 w，不會整份放在記憶體。
// 回傳備份裡的資料表名稱。
func (s *Service) CreateSQL(ctx context.Context, w io.Writer, o SQLOptions) (tables []string, err error) {
	return nil, errPending
}

// RestoreOptions 是 restorePostgresBackupSql 的選項。
type RestoreOptions struct {
	// BeforeApply 在整份檢查通過、所有資料表都鎖住之後執行，這時還沒有改到任何資料。
	// 要備份現況時用 tx 讀取，別條連線會等到還原結束。回傳錯誤就不還原。
	BeforeApply func(ctx context.Context, tx pgx.Tx, createdTables []string) error
	// DropIntroducedTables 是還原前要一併刪除的資料表。
	DropIntroducedTables []string
}

// RestoreSQL 對應 restorePostgresBackupSql：全部成功，或完全不變。
//
// 內容不合格是 *ValidationError 或 *LimitError，執行途中失敗是 *TransactionError。
// BeforeApply 的錯誤原樣回傳。成功後會清掉金鑰快取與舊的資料庫連線。
func (s *Service) RestoreSQL(ctx context.Context, src SQLSource, o RestoreOptions) error {
	return errPending
}

// WithRestoreLock 對應 withDatabaseRestoreLock。另一個還原、備份或照片批次處理正在執行時，
// 回傳代碼為 restore_in_progress 的 *InputError。
func (s *Service) WithRestoreLock(ctx context.Context, run func(context.Context) error) error {
	return errPending
}

// ResticTick 對應 runResticBackupTick，做一輪檢查，到時間或有人要求才備份。
//
// 由排程器每 30 秒呼叫一次，另外在 ResticWake 收到通知時立刻呼叫。同時呼叫時只有一個會執行。
// 一次備份可能超過一小時，請傳入關機時會取消的 ctx，被中斷的備份下一輪會接續處理。
func (s *Service) ResticTick(ctx context.Context) error { return errPending }

// ResticWake 在管理員手動要求備份時收到通知，對應 wakeResticBackupScheduler。
func (s *Service) ResticWake() <-chan struct{} { return s.wake }

// ResticConfigured 回答是否設定了備份庫。沒有設定時不必啟動排程。
func (s *Service) ResticConfigured() bool { return false }

// MigrationPhotoDEK 與下面的型別對應 lib/migrationArchive.ts 的同名介面。
type MigrationPhotoDEK struct {
	UserID    string `json:"user_id"`
	DEK       string `json:"dek"`
	CreatedAt int64  `json:"created_at"`
}

type MigrationWebhookSecret struct {
	ID     string `json:"id"`
	Secret string `json:"secret"`
}

type MigrationSecrets struct {
	PhotoDEKs      []MigrationPhotoDEK      `json:"photoDeks"`
	WebhookSecrets []MigrationWebhookSecret `json:"webhookSecrets"`
}

type MigrationCounts struct {
	PhotoDEKs      int `json:"photoDeks"`
	WebhookSecrets int `json:"webhookSecrets"`
}

type MigrationManifest struct {
	FormatVersion      int             `json:"formatVersion"`
	CreatedAt          string          `json:"createdAt"`
	Counts             MigrationCounts `json:"counts"`
	IncludesPhotoFiles bool            `json:"includesPhotoFiles"`
	Checksum           string          `json:"checksum"`
}

// MigrationPayload 是解開並驗證過的搬遷包。SQL 每次從搬遷包重新解密，交給 RestoreSQL 使用。
type MigrationPayload struct {
	Manifest MigrationManifest
	SQL      SQLSource
	SQLBytes int64
	Secrets  MigrationSecrets
}

// ParseMigrationKey 對應 parseMigrationKey。
func ParseMigrationKey(raw string) ([]byte, error) { return nil, errPending }

// GenerateMigrationKey 對應 generateMigrationKey。
func GenerateMigrationKey() string { return "" }

// PackMigrationArchive 對應 buildMigrationPayload 加上 packMigrationArchive，邊產生邊加密。
//
// writeSQL 通常直接呼叫 CreateSQL。dst 要從頭開始寫，失敗時內容不完整，呼叫端要刪掉。
func PackMigrationArchive(dst io.WriteSeeker, key []byte, secrets MigrationSecrets, now time.Time, writeSQL func(io.Writer) error) (manifest MigrationManifest, sqlBytes int64, err error) {
	return MigrationManifest{}, 0, errPending
}

// UnpackMigrationArchive 對應 unpackMigrationArchive。整份驗證通過才回傳，
// 用到 payload.SQL 的期間 src 不能關閉。
func UnpackMigrationArchive(src io.ReaderAt, size int64, key []byte) (*MigrationPayload, error) {
	return nil, errPending
}
