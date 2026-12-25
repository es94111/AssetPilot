package imports

import (
	"context"
	"errors"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	batchSize = 500 // 每次寫入的列數，也是更新進度的間隔
	// importTimeout 是整個匯入的期限，資料庫一直沒有回應時才會用到，避免鎖永遠不放。
	importTimeout = 5 * time.Minute
	stageUnknown  = "unknown"
)

type handlers struct{ d *core.Deps }

// Register 登記帳戶、分類、交易匯入與進度查詢。對帳匯入另外登記。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("imports", "GET /api/imports/progress", d.Access.User(h.progress))
	rt.API("imports", "POST /api/accounts/import",
		d.Access.LedgerWrite(h.importRows("import_accounts", PhaseValidating, importAccounts)))
	rt.API("imports", "POST /api/categories/import",
		d.Access.LedgerWrite(h.importRows("import_categories", PhaseValidating, importCategories)))
	rt.API("imports", "POST /api/transactions/import",
		d.Access.LedgerWrite(h.importRows("import_transactions", stageUnknown, importTransactions)))

	apitoken.BindLedger(rt, d, "GET /api/imports/progress", h.progress, apitoken.ActivityRead)
	apitoken.BindLedger(rt, d, "POST /api/accounts/import", h.importRows("import_accounts", PhaseValidating, importAccounts), apitoken.BatchWrite, apitoken.AccountsWrite)
	apitoken.BindLedger(rt, d, "POST /api/categories/import", h.importRows("import_categories", PhaseValidating, importCategories), apitoken.BatchWrite, apitoken.CategoriesWrite)
	apitoken.BindLedger(rt, d, "POST /api/transactions/import", h.importRows("import_transactions", stageUnknown, importTransactions), apitoken.BatchWrite, apitoken.TransactionsWrite, apitoken.AccountsWrite, apitoken.CategoriesWrite, apitoken.ActivityWrite)
}

func (h handlers) progress(_ *http.Request, id auth.Identity) (*httpapi.Response, error) {
	p, ok := StateFrom(h.d).Progress(id.OwnerID)
	if !ok {
		return httpapi.JSON(http.StatusOK, map[string]any{"active": false})
	}
	return httpapi.JSON(http.StatusOK, struct {
		Active bool `json:"active"`
		Progress
	}{true, p})
}

// job 是一次匯入在交易裡需要的資料。
type job struct {
	input
	d       *core.Deps
	run     *Run
	ownerID string
	now     time.Time
	stage   string // 失敗時回報的階段
}

// inBatches 分批寫入 n 列，每批之後更新進度。
func (j *job) inBatches(n int, write func(lo, hi int) error) error {
	for lo := 0; lo < n; lo += batchSize {
		hi := min(lo+batchSize, n)
		if err := write(lo, hi); err != nil {
			return err
		}
		j.run.Update(hi, PhaseWriting)
	}
	return nil
}

type result struct {
	body      any
	processed int
	audit     successAudit
}

type successAudit struct {
	Rows           int      `json:"rows"`
	Imported       int      `json:"imported"`
	Skipped        int      `json:"skipped"`
	Errors         int      `json:"errors"`
	Warnings       int      `json:"warnings"`
	UnknownColumns []string `json:"unknown_columns,omitzero"` // 只有交易匯入才有，沒有時是 []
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

// importRows 是三種匯入共用的流程：取得匯入鎖、在一個交易裡執行 work、記錄結果與稽核。
//
// stage 是 work 執行前就失敗時回報的階段。work 遇到死結會整段重跑，不能留下上一次的狀態。
func (h handlers) importRows(action, stage string, work func(context.Context, pgx.Tx, *job) (result, error)) access.Handler {
	return func(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
		in, err := readInput(r)
		if err != nil {
			return nil, err
		}
		run, ok := StateFrom(h.d).Begin(id.OwnerID, len(in.rows))
		if !ok {
			return httpapi.JSON(http.StatusConflict, map[string]string{
				"error": "IMPORT_IN_PROGRESS", "message": "您已有匯入進行中，請稍候完成後再試",
			})
		}
		defer run.Close()

		// 使用者離開後仍把匯入做完，和 Node 相同。
		ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), importTimeout)
		defer cancel()
		j := &job{input: in, d: h.d, run: run, ownerID: id.OwnerID, now: h.d.Now(), stage: stage}
		var out result
		err = h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
			j.stage = stage
			var err error
			if out, err = work(ctx, tx, j); err == nil {
				j.stage = PhaseFinalizing // 剩下提交，發票配對的觸發器在這時才執行
			}
			return err
		})

		entry := audit.Entry{UserID: id.ActorID, LedgerID: id.SharedLedgerID(), Role: "user", Action: action}
		if id.IsAdmin {
			entry.Role = "admin"
		}
		entry.IPAddress, entry.UserAgent = h.d.Audit.Client(r)
		if err != nil {
			run.Fail(len(in.rows), PhaseFinalizing)
			message := failureMessage(err)
			h.d.Log.Error("匯入失敗，資料已還原", "action", action, "userId", id.OwnerID, "stage", j.stage, "err", err)
			entry.Result = "failed"
			entry.Metadata = failureAudit{len(in.rows), j.stage, textx.Slice(message, 200)}
			h.d.Audit.WriteOperation(ctx, entry)
			if errors.Is(err, store.ErrLedgerGone) {
				return nil, err
			}
			return httpapi.JSON(http.StatusInternalServerError, failureBody{"匯入失敗", message, j.stage})
		}
		run.Finish(out.processed, len(in.rows), PhaseFinalizing)
		entry.Result, entry.Metadata = "success", out.audit
		h.d.Audit.WriteOperation(ctx, entry)
		return httpapi.JSON(http.StatusOK, out.body)
	}
}

// failureMessage 是回應與稽核裡的失敗原因。資料庫的錯誤和 Node 一樣只取主要訊息，
// 其他錯誤可能帶有連線位置，不直接送出。
func failureMessage(err error) string {
	var pg *pgconn.PgError
	var row nullRowError
	switch {
	case errors.As(err, &row):
		return row.Error()
	case errors.As(err, &pg):
		return pg.Message
	case store.IsUnavailable(err):
		return "資料庫目前無法連線，請稍後再試"
	}
	return "匯入沒有完成，請稍後再試"
}
