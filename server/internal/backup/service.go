package backup

import (
	"context"
	"io"
	"os"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// Service 由 From 取得，整個程式共用一份。
type Service struct {
	d       *core.Deps
	wake    chan struct{}
	ticking sync.Mutex
	// 這些只有測試會改短。
	lockWait, confirmWait, restoreLimit, uploadLimit, uploadIdle time.Duration
}

func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service {
		return &Service{d: d, wake: make(chan struct{}, 1), lockWait: tableLockWait, confirmWait: confirmWait, restoreLimit: restoreLimit, uploadLimit: uploadLimit, uploadIdle: uploadIdle}
	})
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

// RestoreOptions 是 restorePostgresBackupSql 的選項。
type RestoreOptions struct {
	// BeforeApply 在整份檢查通過、所有資料表都鎖住之後執行，這時還沒有改到任何資料。
	// 要備份現況時用 tx 讀取，別條連線會等到還原結束。回傳錯誤就不還原。
	BeforeApply func(ctx context.Context, tx pgx.Tx, createdTables []string) error
	// DropIntroducedTables 是還原前要一併刪除的資料表。
	DropIntroducedTables []string
}
