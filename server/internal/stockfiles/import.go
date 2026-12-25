// Package stockfiles 是股票交易與股利的 CSV 匯入，以及 CSV、Excel 匯出。
//
// 兩種匯入都逐列檢查：不合格的列略過並回報原因，其餘在同一個交易裡寫入，資料庫出錯就全部還原。
// 匯入不檢查賣超，和 Node 相同：歷史交易常常分好幾個檔案，先匯入賣出再匯入買進是正常的用法。
package stockfiles

import (
	"context"
	"errors"
	"net/http"
	"strconv"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/imports"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	maxRows   = 20000
	maxBody   = 10 << 20 // 和入口的上限相同
	batchSize = 1000
	// importTimeout 是整個匯入的期限，資料庫一直沒有回應時才會用到，避免匯入鎖永遠不放。
	importTimeout = 5 * time.Minute
)

type handlers struct{ d *core.Deps }

// Register 登記四個端點。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("stocks", "POST /api/stock-transactions/import", d.Access.LedgerWrite(h.importRows("import_stock_transactions", importTrades)))
	rt.API("stocks", "POST /api/stock-dividends/import", d.Access.LedgerWrite(h.importRows("import_stock_dividends", importDividends)))
	rt.API("stocks", "GET /api/stock-transactions/export", d.Access.User(h.exportTrades))
	rt.API("stocks", "GET /api/stock-dividends/export", d.Access.User(h.exportDividends))

	apitoken.BindLedger(rt, d, "GET /api/stock-transactions/export", h.exportTrades, apitoken.ExportRead, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "GET /api/stock-dividends/export", h.exportDividends, apitoken.ExportRead, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "POST /api/stock-transactions/import", h.importRows("import_stock_transactions", importTrades), apitoken.BatchWrite, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "POST /api/stock-dividends/import", h.importRows("import_stock_dividends", importDividends), apitoken.BatchWrite, apitoken.InvestmentsWrite)
}

// running 是進行中的匯入，對應兩個路由各自的 importLocks。
//
// Node 的股票交易、股利和其他匯入（imports.State）各用各的鎖，可以同時進行，進度也查不到，
// 所以不共用 imports.StateFrom。資料的先後由資料庫的鎖保證。結束就移除，筆數不會超過同時處理的請求數。
type running struct {
	mu     sync.Mutex
	active map[[2]string]bool // 稽核動作與資料擁有者
}

func runningFrom(d *core.Deps) *running {
	return core.Shared(d, func(*core.Deps) *running { return &running{active: map[[2]string]bool{}} })
}

func (r *running) begin(action, ownerID string) (release func(), ok bool) {
	key := [2]string{action, ownerID}
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.active[key] {
		return nil, false
	}
	r.active[key] = true
	return func() {
		r.mu.Lock()
		defer r.mu.Unlock()
		delete(r.active, key)
	}, true
}

// job 是一次匯入。交易重跑時會換成新的一份，不留下上一次的結果。
type job struct {
	d        *core.Deps
	ownerID  string
	rows     []any
	stage    string // 失敗時回報的階段
	imported int
	skipped  int
	errors   []rowError
}

type rowError struct {
	Row    int    `json:"row"`
	Reason string `json:"reason"`
}

// reject 略過一列並記下原因。idx 從 0 起算，加上標題列後才是檔案裡的列號。
func (j *job) reject(idx int, reason string) {
	j.errors = append(j.errors, rowError{idx + 2, reason})
	j.skipped++
}

type importBody struct {
	Imported int        `json:"imported"`
	Skipped  int        `json:"skipped"`
	Errors   []rowError `json:"errors"`
	Warnings []string   `json:"warnings"` // Node 保留的欄位，一直是空的
}

type successAudit struct {
	Rows     int `json:"rows"`
	Imported int `json:"imported"`
	Skipped  int `json:"skipped"`
	Errors   int `json:"errors"`
	Warnings int `json:"warnings"`
}

type failureAudit struct {
	Rows   int    `json:"rows"`
	Stage  string `json:"failure_stage"`
	Reason string `json:"failure_reason"`
}

type failureBody struct {
	Error    string `json:"error"`
	Message  string `json:"message"`
	FailedAt string `json:"failedAt"`
}

func (h handlers) importRows(action string, work func(context.Context, pgx.Tx, *job) error) access.Handler {
	return func(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
		rows, _ := jsin.Read(r.Body, maxBody)["rows"].([]any)
		if len(rows) == 0 {
			return nil, httpapi.Reject(http.StatusBadRequest, "沒有資料")
		}
		if len(rows) > maxRows {
			return nil, httpapi.Reject(http.StatusRequestEntityTooLarge, "單次最多匯入 "+strconv.Itoa(maxRows)+" 筆，請分批上傳")
		}
		if row := imports.NulRow(rows); row > 0 {
			return nil, httpapi.Reject(http.StatusBadRequest, imports.NulMessage(row))
		}
		release, ok := runningFrom(h.d).begin(action, id.OwnerID)
		if !ok {
			return httpapi.JSON(http.StatusConflict, map[string]string{
				"error": "IMPORT_IN_PROGRESS", "message": "您已有匯入進行中，請稍候完成後再試",
			})
		}
		defer release()

		// 使用者離開後仍把匯入做完，和 Node 相同。
		ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), importTimeout)
		defer cancel()
		var j *job
		run := func(tx pgx.Tx) error {
			j = &job{d: h.d, ownerID: id.OwnerID, rows: rows, stage: imports.PhaseValidating, errors: []rowError{}}
			// 帳戶也要鎖住，讀到的帳戶才不會在寫入前被刪除。
			for _, domain := range []string{"accounts", "stocks"} {
				if err := store.LockOwner(ctx, tx, domain, id.OwnerID); err != nil {
					return err
				}
			}
			if err := work(ctx, tx, j); err != nil {
				return err
			}
			j.stage = imports.PhaseFinalizing // 剩下提交
			return nil
		}
		err := h.d.Store.InTx(ctx, run)
		// 交易的識別碼可以沿用匯出檔裡的。兩個使用者同時匯入同一份檔案時，兩邊都會以為還沒有人用，
		// 後寫入的會撞到主鍵。重跑一次就看得到對方的資料，改用新的識別碼。
		for retry := 0; store.IsUnique(err) && retry < 2; retry++ {
			err = h.d.Store.InTx(ctx, run)
		}

		entry := audit.Entry{UserID: id.ActorID, LedgerID: id.SharedLedgerID(), Role: "user", Action: action} // 管理員也記為 user，和 Node 相同
		entry.IPAddress, entry.UserAgent = h.d.Audit.Client(r)
		if err != nil {
			stage := imports.PhaseValidating
			if j != nil {
				stage = j.stage
			}
			message := failureMessage(err)
			h.d.Log.Error("匯入失敗，資料已還原", "action", action, "userId", id.OwnerID, "stage", stage, "err", err)
			entry.Result = "failed"
			entry.Metadata = failureAudit{len(rows), stage, textx.Slice(message, 200)}
			h.d.Audit.WriteOperation(ctx, entry)
			if errors.Is(err, store.ErrLedgerGone) {
				return nil, err
			}
			return httpapi.JSON(http.StatusInternalServerError, failureBody{"匯入失敗", message, stage})
		}
		entry.Result = "success"
		entry.Metadata = successAudit{Rows: len(rows), Imported: j.imported, Skipped: j.skipped, Errors: len(j.errors)}
		h.d.Audit.WriteOperation(ctx, entry)
		return httpapi.JSON(http.StatusOK, importBody{j.imported, j.skipped, j.errors, []string{}})
	}
}

// errNullRow 是資料列為 null 時的錯誤。Node 讀取欄位會直接拋出，整批失敗，文字也會出現在回應裡。
var errNullRow = errors.New("Cannot read properties of null (reading 'date')") //nolint:staticcheck // 文字和 Node 相同

// failureMessage 和其他匯入相同：資料庫的錯誤只取主要訊息，其他錯誤可能帶有連線位置，不直接送出。
func failureMessage(err error) string {
	if errors.Is(err, errNullRow) {
		return errNullRow.Error()
	}
	if pg, ok := errors.AsType[*pgconn.PgError](err); ok {
		return pg.Message
	}
	if store.IsUnavailable(err) {
		return "資料庫目前無法連線，請稍後再試"
	}
	return "匯入沒有完成，請稍後再試"
}
