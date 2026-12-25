package reconciliation

import (
	"context"
	"errors"
	"fmt"
	"math"
	"net/http"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/imports"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	phaseMatching = "matching" // 其他階段的名稱在 imports
	maxErrors     = 50         // 回應與稽核最多列出的錯誤列數
	batchSize     = 1000
	// importTimeout 是整個匯入的期限，資料庫一直沒有回應時才會用到，避免匯入鎖永遠不放。
	importTimeout = 5 * time.Minute
)

// refusal 是不接受的檔案或設定，對應 Node 的 reject。
type refusal struct {
	status  int
	message string
	rows    *badRows
}

type badRows struct {
	Errors  []imports.CSVRowError `json:"errors"`
	Headers []string              `json:"headers"`
}

func (e *refusal) Error() string { return e.message }

// fileError 是整份檔案無法解析，對應 OfxParseError 與 ReconciliationCsvError。
type fileError struct{ error }

// errInvalidDate 對應日期超出 JavaScript 的範圍時 toISOString 拋出的 RangeError。
var errInvalidDate = errors.New("日期超出可用範圍")

// statement 是解析後的對帳檔。
type statement struct {
	entries      []StatementEntry
	kind         any // CSV 照請求內容原樣回傳，通常是文字
	currency     string
	periodStart  string
	periodEnd    string
	profileID    string
	skipped      *object
	first, last  string // 最早與最晚的交易日
	format, name string
}

type job struct {
	h         handlers
	id        auth.Identity
	body      *object
	run       *imports.Run
	stage     string // 失敗時回報的階段
	st        statement
	accountID string
	window    float64
	sessionID string
	match     MatchResult
}

type importResult struct {
	SessionID      string  `json:"sessionId"`
	SourceFormat   string  `json:"sourceFormat"`
	SourceKind     rawJSON `json:"sourceKind"`
	Filename       string  `json:"filename"`
	Currency       string  `json:"currency"`
	PeriodStart    string  `json:"periodStart"`
	PeriodEnd      string  `json:"periodEnd"`
	DateFrom       string  `json:"dateFrom"`
	DateTo         string  `json:"dateTo"`
	StatementTotal int     `json:"statementTotal"`
	LedgerTotal    int     `json:"ledgerTotal"`
	MatchedCount   int     `json:"matchedCount"`
	Counts         Counts  `json:"counts"`
	SkippedTypes   rawJSON `json:"skippedTypes"`
}

type successAudit struct {
	Filename       string  `json:"filename"`
	Rows           int     `json:"rows"`
	Imported       int     `json:"imported"`
	Skipped        int     `json:"skipped"`
	DateFrom       string  `json:"dateFrom"`
	DateTo         string  `json:"dateTo"`
	SessionID      string  `json:"reconciliation_session_id"`
	ProfileID      string  `json:"reconciliation_profile_id"`
	SourceFormat   string  `json:"source_format"`
	SourceKind     rawJSON `json:"source_kind"`
	StatementTotal int     `json:"statement_total"`
	LedgerTotal    int     `json:"ledger_total"`
	Matched        int     `json:"matched"`
	Counts
}

type failureAudit struct {
	Filename string                `json:"filename"`
	Stage    string                `json:"failure_stage"`
	Reason   string                `json:"failure_reason"`
	Errors   []imports.CSVRowError `json:"errors,omitzero"`
}

type failureBody struct {
	Error    string `json:"error"`
	Message  string `json:"message"`
	FailedAt string `json:"failedAt"`
}

// importStatement 對應 POST /api/reconciliation/import。
//
// 和 Node 相同，同一份檔案再送一次會建立另一筆對帳紀錄，不視為重複。
// 內容長度在入口就限制為 10 MiB，所以 Node 的 25 MB 檢查不會用到；兩萬筆的上限由解析器檢查。
func (h handlers) importStatement(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, err := readBody(r)
	if err != nil {
		return nil, err
	}
	run, ok := imports.StateFrom(h.d).Begin(id.OwnerID, 0)
	if !ok {
		return nil, httpapi.Reject(http.StatusConflict, "您已有匯入進行中，請稍候完成後再試")
	}
	defer run.Close()
	// 使用者離開後仍把匯入做完，和 Node 相同。
	ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), importTimeout)
	defer cancel()

	j := &job{h: h, id: id, body: body, run: run, stage: imports.PhaseParsing, accountID: textOr(body.get("accountId")), window: 3}
	j.st.name, j.st.format = textx.Slice(textOr(body.get("filename")), 255), "csv"
	if body.get("format") == "ofx" {
		j.st.format = "ofx"
	}
	if days := body.get("dateWindowDays"); days != nil {
		if j.window = number(days); !(j.window > 0) { // 包含 NaN
			j.window = 0
		}
	}
	err = j.parse(ctx)
	if err == nil {
		err = h.d.Store.InTx(ctx, func(tx pgx.Tx) error { return j.save(ctx, tx) })
	}
	entry := h.auditEntry(r, id, "import_reconciliation")
	if err != nil {
		run.Fail(len(j.st.entries), j.stage)
		status, response, failed := j.failure(err)
		entry.Result, entry.Metadata = "failed", failed
		h.d.Audit.WriteOperation(ctx, entry)
		if errors.Is(err, store.ErrLedgerGone) {
			return nil, err
		}
		return httpapi.JSON(status, response)
	}
	n := len(j.st.entries)
	run.Finish(n, n, imports.PhaseWriting)
	entry.Result, entry.Metadata = "success", successAudit{
		Filename: j.st.name, Rows: n, Imported: n, DateFrom: j.st.first, DateTo: j.st.last,
		SessionID: j.sessionID, ProfileID: j.st.profileID, SourceFormat: j.st.format, SourceKind: rawJSON{j.st.kind},
		StatementTotal: n, LedgerTotal: j.match.LedgerTotal, Matched: j.match.MatchedCount, Counts: j.match.Counts,
	}
	h.d.Audit.WriteOperation(ctx, entry)
	return httpapi.JSON(http.StatusOK, importResult{
		SessionID: j.sessionID, SourceFormat: j.st.format, SourceKind: rawJSON{j.st.kind}, Filename: j.st.name, Currency: j.st.currency,
		PeriodStart: normalizePeriod(j.st.periodStart), PeriodEnd: normalizePeriod(j.st.periodEnd),
		DateFrom: j.st.first, DateTo: j.st.last, StatementTotal: n, LedgerTotal: j.match.LedgerTotal,
		MatchedCount: j.match.MatchedCount, Counts: j.match.Counts, SkippedTypes: rawJSON{j.st.skipped},
	})
}

// rawJSON 讓保留順序的值可以放進回應。
type rawJSON struct{ v any }

func (r rawJSON) MarshalJSON() ([]byte, error) { return appendJSON(nil, r.v), nil }

// failure 決定失敗時的狀態碼、回應與稽核內容。
func (j *job) failure(err error) (int, any, failureAudit) {
	audit := failureAudit{Filename: j.st.name, Stage: j.stage}
	if refused, ok := errors.AsType[*refusal](err); ok {
		audit.Reason = textx.Slice(refused.message, 200)
		response := struct {
			Error string `json:"error"`
			*badRows
		}{refused.message, refused.rows}
		if refused.rows != nil {
			audit.Errors = refused.rows.Errors
		}
		return refused.status, response, audit
	}
	if bad, ok := errors.AsType[fileError](err); ok {
		audit.Reason = textx.Slice(bad.Error(), 200)
		return http.StatusBadRequest, failureBody{bad.Error(), bad.Error(), j.stage}, audit
	}
	j.h.d.Log.Error("對帳匯入失敗，資料已還原", "userId", j.id.OwnerID, "stage", j.stage, "err", err)
	message := failureMessage(err)
	audit.Reason = textx.Slice(message, 200)
	return http.StatusInternalServerError, failureBody{"對帳匯入失敗，已整批回滾", message, j.stage}, audit
}

// failureMessage 和其他匯入相同：資料庫的錯誤只取主要訊息，其他錯誤可能帶有連線位置，不直接送出。
func failureMessage(err error) string {
	if errors.Is(err, errInvalidDate) {
		return "Invalid time value" // JavaScript 的原文會出現在回應裡
	}
	if pg, ok := errors.AsType[*pgconn.PgError](err); ok {
		return pg.Message
	}
	if store.IsUnavailable(err) {
		return "資料庫目前無法連線，請稍後再試"
	}
	return "匯入沒有完成，請稍後再試"
}

func refuse(status int, message string) error { return &refusal{status: status, message: message} }

// parse 解析對帳檔。整份檔案都合法才會進到資料庫交易。
func (j *job) parse(ctx context.Context) error {
	content := textOr(j.body.get("content"))
	if textx.Trim(content) == "" {
		return refuse(http.StatusBadRequest, "缺少對帳檔內容（content）")
	}
	j.st.skipped = &object{values: map[string]any{}}
	var err error
	if j.st.format == "ofx" {
		err = j.parseOFX(content)
	} else {
		err = j.parseCSV(ctx, content)
	}
	if err != nil {
		return err
	}
	if len(j.st.entries) == 0 {
		return refuse(http.StatusBadRequest, "對帳檔中沒有可匯入的交易")
	}
	return nil
}

func (j *job) parseOFX(content string) error {
	parsed, err := imports.ParseOFX(content)
	if err != nil {
		return fileError{err}
	}
	// 同一份檔案可以有好幾個帳戶，方向已在解析時逐一判斷，這裡只決定整份檔案的來源。
	j.st.kind = "bank"
	for _, kind := range []string{"credit_card", "investment"} {
		if slices.Contains(parsed.Kinds, kind) {
			j.st.kind = kind
			break
		}
	}
	for _, name := range parsed.SkippedOrder {
		j.st.skipped.set(name, float64(parsed.SkippedTypes[name]))
	}
	j.st.currency = parsed.Currency
	if j.st.currency == "" {
		j.st.currency = "TWD"
	}
	j.st.periodStart, j.st.periodEnd = parsed.PeriodStart, parsed.PeriodEnd
	j.st.first, j.st.last = parsed.DateFrom, parsed.DateTo
	j.st.entries = make([]StatementEntry, len(parsed.Transactions))
	for i, t := range parsed.Transactions { // OFX 沒有列號，用順序代替
		j.st.entries[i] = StatementEntry{Line: i + 1, Date: t.Date, Amount: t.Amount, Direction: t.Direction, Description: t.Description, FitID: t.FitID}
	}
	return nil
}

func (j *job) parseCSV(ctx context.Context, content string) error {
	if j.st.kind = j.body.get("sourceKind"); !jsin.Truthy(j.st.kind) {
		j.st.kind = "bank"
	}
	j.st.currency = "TWD"
	profile := j.body.get("profile")
	if v := j.body.get("profileId"); jsin.Truthy(v) {
		id := jsin.Text(v)
		raw, err := dbq.New(j.h.d.Store.Pool).ReconciliationProfileConfig(ctx, dbq.ReconciliationProfileConfigParams{ID: id, UserID: j.id.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return refuse(http.StatusNotFound, "找不到指定的欄位對應設定")
		}
		if err != nil {
			return err
		}
		config := profileConfig(raw)
		if config == nil {
			return refuse(http.StatusBadRequest, "欄位對應設定內容毀損，請重新建立")
		}
		profile, j.st.profileID = config, id
	}
	if !jsin.Truthy(profile) {
		return refuse(http.StatusBadRequest, "缺少 CSV 欄位對應設定（profile 或 profileId）")
	}
	parsed, err := imports.ParseReconciliationCSV(content, csvProfile(profile))
	if err != nil {
		return fileError{err}
	}
	if n := len(parsed.Errors); n > 0 { // 有任何一列看不懂就整批拒絕
		return &refusal{http.StatusBadRequest, fmt.Sprintf("CSV 有 %d 列無法解析，已取消整批匯入", n),
			&badRows{parsed.Errors[:min(n, maxErrors)], parsed.Headers}}
	}
	j.st.entries = make([]StatementEntry, len(parsed.Rows))
	for i, row := range parsed.Rows {
		j.st.entries[i] = StatementEntry{Line: row.Line, Date: row.Date, Amount: row.Amount, Direction: row.Direction, Description: row.Description, FitID: row.FitID}
		if i == 0 || row.Date < j.st.first {
			j.st.first = row.Date
		}
		j.st.last = max(j.st.last, row.Date)
	}
	j.st.periodStart, j.st.periodEnd = j.st.first, j.st.last
	return nil
}

// save 在交易裡讀取帳本、比對並寫入結果。遇到死結會整段重跑，所以每次都從頭計算。
//
// 對帳不修改帳本，但寫入時要先拿帳戶與交易的鎖，保存的結果才不會指向比對途中已被刪除的帳戶或交易。
func (j *job) save(ctx context.Context, tx pgx.Tx) error {
	j.stage = phaseMatching
	j.run.Update(len(j.st.entries), phaseMatching)
	for _, domain := range []string{"accounts", "transactions"} {
		if err := store.LockOwner(ctx, tx, domain, j.id.OwnerID); err != nil {
			return err
		}
	}
	q := dbq.New(tx)
	if j.accountID != "" {
		owned, err := q.ReconciliationAccountExists(ctx, dbq.ReconciliationAccountExistsParams{ID: j.accountID, UserID: j.id.OwnerID})
		if err != nil {
			return err
		}
		if !owned {
			return refuse(http.StatusNotFound, "找不到指定的帳戶")
		}
	}
	ledger, err := j.loadLedger(ctx, q)
	if err != nil {
		return err
	}
	j.match = Match(ledger, j.st.entries, j.window)

	j.stage = imports.PhaseWriting
	j.run.Update(len(j.st.entries), imports.PhaseWriting)
	return j.persist(ctx, q)
}

// loadLedger 對應 loadLedgerEntries。期間往前後各延伸 window 天，
// 否則邊界外的交易會被誤判成「對帳單有、帳本無」。
func (j *job) loadLedger(ctx context.Context, q *dbq.Queries) ([]LedgerEntry, error) {
	from, err := shiftDate(j.st.first, -j.window)
	if err != nil {
		return nil, err
	}
	to, err := shiftDate(j.st.last, j.window)
	if err != nil {
		return nil, err
	}
	rows, err := q.ReconciliationLedger(ctx, dbq.ReconciliationLedgerParams{UserID: j.id.OwnerID, DateFrom: from, DateTo: to, AccountID: j.accountID})
	if err != nil {
		return nil, err
	}
	out := make([]LedgerEntry, len(rows))
	for i, row := range rows {
		amount := row.Amount
		if math.IsNaN(amount) {
			amount = 0
		}
		// 舊交易的台幣金額可能是 0 或 NULL，這時改用原本的金額。
		if twd := row.TwdAmount; twd != nil && *twd != 0 && !math.IsNaN(*twd) && !math.IsInf(*twd, 0) {
			amount = *twd
		}
		var words []string
		for _, s := range []*string{row.Category, row.Note} {
			if s != nil && *s != "" {
				words = append(words, *s)
			}
		}
		direction := "debit"
		if row.Type == "income" || row.Type == "transfer_in" {
			direction = "credit"
		}
		out[i] = LedgerEntry{ID: row.ID, Date: row.Date, Amount: math.Abs(amount), Direction: direction,
			Description: textx.Slice(strings.Join(words, " · "), 500)}
	}
	return out, nil
}

const dayMS = 86400000

// shiftDate 把日期移動 days 天，可以有小數。超出 JavaScript 的日期範圍時回傳 errInvalidDate。
// 年份超過 9999 時和 toISOString().slice(0, 10) 一樣，得到 +012026-01 這種文字。
func shiftDate(date string, days float64) (string, error) {
	ms := math.Trunc(utcDays(date)*dayMS + days*dayMS)
	if !(math.Abs(ms) <= 8.64e15) {
		return "", errInvalidDate
	}
	at := time.UnixMilli(int64(ms)).UTC()
	switch year := at.Year(); {
	case year > 9999:
		return fmt.Sprintf("+%06d-%02d", year, at.Month()), nil
	case year < 0:
		return fmt.Sprintf("-%06d-%02d", -year, at.Month()), nil
	}
	return at.Format(time.DateOnly), nil
}

func normalizePeriod(date string) string {
	if normalized := usertime.NormalizeDate(date); normalized != "" {
		return normalized
	}
	return date
}

// persist 對應 persistReconciliationResult。
func (j *job) persist(ctx context.Context, q *dbq.Queries) error {
	j.sessionID = ids.New()
	now := j.h.d.Now().UnixMilli()
	if err := q.ReconciliationInsertSession(ctx, dbq.ReconciliationInsertSessionParams{
		ID: j.sessionID, UserID: j.id.OwnerID, LedgerID: ledgerID(j.id), AccountID: j.accountID,
		SourceKind: jsin.Text(j.st.kind), SourceFormat: j.st.format, Filename: j.st.name,
		ProfileID: textx.Slice(j.st.profileID, 64), Currency: textx.Slice(j.st.currency, 8),
		PeriodStart: normalizePeriod(j.st.periodStart), PeriodEnd: normalizePeriod(j.st.periodEnd),
		StatementTotal: int64(len(j.st.entries)), LedgerTotal: int64(j.match.LedgerTotal), MatchedCount: int64(j.match.MatchedCount),
		LedgerOnlyCount: j.match.Counts.LedgerOnly, StatementOnlyCount: j.match.Counts.StatementOnly,
		AmountMismatchCount: j.match.Counts.AmountMismatch,
		SkippedTypes:        string(appendJSON(nil, j.st.skipped)), CreatedAt: now,
	}); err != nil {
		return err
	}
	for part := range slices.Chunk(j.match.Diffs, batchSize) {
		p := dbq.ReconciliationInsertItemsParams{SessionID: j.sessionID, UserID: j.id.OwnerID, CreatedAt: now}
		for _, d := range part {
			p.Ids = append(p.Ids, ids.New())
			p.Kinds = append(p.Kinds, d.Kind)
			p.Confidences = append(p.Confidences, d.Confidence)
			p.LedgerIds = append(p.LedgerIds, d.LedgerID)
			p.StatementLines = append(p.StatementLines, int64(d.StatementLine))
			p.Dates = append(p.Dates, d.Date)
			p.Directions = append(p.Directions, d.Direction)
			p.LedgerAmounts = append(p.LedgerAmounts, string(store.JSNumber(d.LedgerAmount)))
			p.StatementAmounts = append(p.StatementAmounts, string(store.JSNumber(d.StatementAmount)))
			p.Differences = append(p.Differences, string(store.JSNumber(d.Difference)))
			p.LedgerDescriptions = append(p.LedgerDescriptions, d.LedgerDescription)
			p.StatementDescriptions = append(p.StatementDescriptions, d.StatementDescription)
		}
		if err := q.ReconciliationInsertItems(ctx, p); err != nil {
			return err
		}
	}
	return nil
}
