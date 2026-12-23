package userdata

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"maps"
	"net/http"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// maxBundle 對應 MAX_BUNDLE_BYTES。入口目前先限制在 10 MiB，和 Next.js 相同。
const maxBundle = 200 << 20

type tableSummary struct {
	Inserted int `json:"inserted"`
	Skipped  int `json:"skipped"`
}

type restoreSummary struct {
	PerTable            map[string]*tableSummary `json:"perTable"`
	AttachmentsRestored int                      `json:"attachmentsRestored"`
	AttachmentsFailed   int                      `json:"attachmentsFailed"`
}

// restoreBundle 對應 POST /api/account/data-bundle：只補回缺少的資料，不刪除也不覆蓋既有的。
func (h handlers) restoreBundle(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, err := io.ReadAll(io.LimitReader(r.Body, maxBundle+1))
	switch {
	case err != nil:
		return nil, err
	case len(body) == 0:
		return nil, httpapi.Reject(http.StatusBadRequest, "請選擇要還原的備份檔")
	case len(body) > maxBundle:
		return nil, httpapi.Reject(http.StatusBadRequest, "備份檔過大（上限 200 MB）")
	}
	summary, err := h.restore(r.Context(), id, requestedLedger(r), body)
	if err != nil {
		h.writeAudit(r, id, "restore_data_bundle", "failed", map[string]string{"failure_reason": textx.Slice(err.Error(), 200)})
		var bad bundleError
		if errors.As(err, &bad) {
			return nil, httpapi.Reject(http.StatusBadRequest, bad.Error())
		}
		return nil, err
	}
	inserted, skipped := 0, 0
	for _, t := range summary.PerTable {
		inserted, skipped = inserted+t.Inserted, skipped+t.Skipped
	}
	h.writeAudit(r, id, "restore_data_bundle", "success", struct {
		ByteSize int `json:"byteSize"`
		Imported int `json:"imported"`
		Skipped  int `json:"skipped"`
	}{len(body), inserted, skipped})
	return httpapi.JSON(http.StatusOK, struct {
		OK      bool   `json:"ok"`
		Message string `json:"message"`
		restoreSummary
	}{true, fmt.Sprintf("還原完成：新增 %d 筆、略過 %d 筆已存在資料、還原圖片 %d 張", inserted, skipped, summary.AttachmentsRestored), summary})
}

// restore 對應 restoreUserBundle。
//
// Node 先存照片再寫資料列，失敗時回頭刪除照片。這裡先寫資料列，成功後才存照片，
// 資料列失敗時就沒有照片要收拾。單張照片失敗時兩邊相同，只計入 attachmentsFailed。
func (h handlers) restore(ctx context.Context, id auth.Identity, ledgerID string, body []byte) (restoreSummary, error) {
	// 還原一律寫入這個範圍，無法用備份把資料放進別人的帳本。
	scope, err := bundleScope(ctx, h.d, id, ledgerID)
	if err != nil {
		return restoreSummary{}, err
	}
	files, err := openBundle(body)
	if err != nil {
		return restoreSummary{}, err
	}
	if err := checkManifest(files); err != nil {
		return restoreSummary{}, err
	}
	photos, err := files.rows(attachmentsTable)
	if err != nil {
		return restoreSummary{}, err
	}
	tables := map[string][]row{}
	for _, t := range dataTables {
		if tables[t.name], err = files.rows(t.name); err != nil {
			return restoreSummary{}, err
		}
	}
	for _, t := range legacyTables {
		if tables[t.name], err = files.rows(t.name); err != nil {
			return restoreSummary{}, err
		}
		if len(tables[t.name]) == 0 {
			continue
		}
		exists, err := dbq.New(h.d.Store.Pool).UserDataTableExists(ctx, t.name)
		if err != nil {
			return restoreSummary{}, err
		}
		if !exists {
			return restoreSummary{}, bundleError("備份包含舊版雲端發票資料（" + t.name + "），但目前資料庫沒有相容資料表；已停止還原以避免遺失資料。請使用仍支援舊資料表的版本還原後再備份。")
		}
	}

	unlock, err := core.Shared(h.d, newRestoreQueue).lock(ctx, scope.OwnerID)
	if err != nil {
		return restoreSummary{}, err
	}
	defer unlock()
	var out restoreSummary
	err = h.d.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
		out.PerTable, err = restoreRows(ctx, tx, scope, tables)
		return err
	})
	if err != nil {
		return restoreSummary{}, err
	}
	// 資料已經寫入，使用者離開也要把照片存完。
	err = h.restorePhotos(context.WithoutCancel(ctx), scope.OwnerID, files, photos, &out)
	return out, err
}

func checkManifest(files bundleReader) error {
	v, err := files.json("manifest.json")
	if err != nil {
		return err
	}
	manifest, ok := v.(map[string]any)
	switch {
	case !ok:
		return bundleError("備份檔缺少 manifest.json，請確認這是 AssetPilot 完整備份")
	case jsin.String(manifest["format"]) != bundleFormat:
		return bundleError("這不是 AssetPilot 完整備份檔")
	case jsin.Number(manifest["version"]) > bundleVersion:
		return bundleError("備份檔版本較新，請先更新 AssetPilot 後再還原")
	}
	return nil
}

// row 是備份檔裡的一列，數字是 float64。
type row map[string]any

// rows 讀出一張表，略過不是物件的內容。沒有這個檔案時是空的，舊備份會缺少較新的表。
func (b bundleReader) rows(table string) ([]row, error) {
	v, err := b.json("data/" + table + ".json")
	if err != nil {
		return nil, err
	}
	list, _ := v.([]any)
	rows := make([]row, 0, len(list))
	for _, item := range list {
		if m, ok := item.(map[string]any); ok {
			rows = append(rows, m)
		}
	}
	return rows, nil
}

func (h handlers) restorePhotos(ctx context.Context, ownerID string, files bundleReader, photos []row, out *restoreSummary) error {
	summary := &tableSummary{}
	out.PerTable[attachmentsTable] = summary
	q := dbq.New(h.d.Store.Pool)
	for _, raw := range photos {
		id := jsin.String(raw["id"])
		if id == "" {
			continue
		}
		exists, err := q.UserDataAttachmentExists(ctx, id)
		if err != nil {
			return err
		}
		if exists {
			summary.Skipped++
			continue
		}
		body, ok, err := files.read("attachments/" + id)
		if err == nil && ok {
			err = attachments.From(h.d).RestoreFromBundle(ctx, ownerID, attachmentRow(raw), body)
		}
		if err != nil || !ok {
			if store.IsUnavailable(err) {
				return err
			}
			out.AttachmentsFailed++
			continue
		}
		summary.Inserted++
		out.AttachmentsRestored++
	}
	return nil
}

// attachmentRow 只取還原會用到的欄位。儲存位置由目前的設定決定，內容類型由照片本身判斷。
func attachmentRow(raw row) attachments.Row {
	return attachments.Row{
		ID: jsin.String(raw["id"]), TransactionID: jsin.String(raw["transaction_id"]), Filename: jsin.String(raw["filename"]),
		MimeType: jsin.String(raw["mime_type"]), CreatedAt: integer(raw["created_at"]),
	}
}

// integer 對應 Number(value) || 0，太大的數字也當成 0。
func integer(v any) int64 {
	if n := jsin.Number(v); n > -1<<53 && n < 1<<53 {
		return int64(n)
	}
	return 0
}

// restoreRows 在同一個交易裡依序補回每張表。
func restoreRows(ctx context.Context, tx pgx.Tx, scope ledger.Scope, tables map[string][]row) (map[string]*tableSummary, error) {
	if err := lockOwner(ctx, tx, scope.OwnerID); err != nil {
		return nil, err
	}
	if !scope.Shared { // 共用帳本沒有發票
		if err := store.LockOwner(ctx, tx, "expense-invoices", scope.OwnerID); err != nil {
			return nil, err
		}
	}
	m := merger{tx: tx, q: dbq.New(tx), scope: scope, tags: map[string]string{}}
	out := map[string]*tableSummary{}
	for _, t := range slices.Concat(dataTables, legacyTables) {
		summary, err := m.table(ctx, t, tables[t.name])
		if err != nil {
			return nil, fmt.Errorf("還原 %s: %w", t.name, err)
		}
		out[t.name] = summary
	}
	return out, nil
}

// merger 把備份的資料列合併到目前的資料。
type merger struct {
	tx    pgx.Tx
	q     *dbq.Queries
	scope ledger.Scope
	tags  map[string]string // 備份的標籤 → 目前同名的標籤
}

const insertBatch = 500

func (m *merger) table(ctx context.Context, t bundleTable, rows []row) (*tableSummary, error) {
	summary := &tableSummary{}
	owned := make([]row, len(rows))
	for i, raw := range rows {
		owned[i] = maps.Clone(raw) // 交易重跑時要從原本的內容開始
		owned[i]["user_id"] = m.scope.OwnerID
	}
	prepare, special := map[string]func(context.Context, row) (bool, error){
		invoicesTable: m.invoice, invoiceItemsTable: m.invoiceItem, tagsTable: m.tag, tagLinksTable: m.tagLink,
	}[t.name]
	if !special {
		for part := range slices.Chunk(owned, insertBatch) {
			if err := m.insert(ctx, t, part, summary); err != nil {
				return nil, err
			}
		}
		return summary, nil
	}
	// 這幾張表的檢查會用到前一列寫入的結果，所以一列一列處理。
	for _, v := range owned {
		keep, err := prepare(ctx, v)
		if err != nil {
			return nil, err
		}
		if !keep {
			summary.Skipped++
			continue
		}
		if err := m.insert(ctx, t, []row{v}, summary); err != nil {
			return nil, err
		}
	}
	return summary, nil
}

// insert 新增還沒有的資料列。主鍵已經存在就略過，不論是資料庫裡的，還是備份裡前面出現過的。
func (m *merger) insert(ctx context.Context, t bundleTable, rows []row, summary *tableSummary) error {
	seen, err := m.existing(ctx, t, rows)
	if err != nil {
		return err
	}
	batch := &pgx.Batch{}
	for _, v := range rows {
		key := keyOf(t, v)
		if seen[key] {
			summary.Skipped++
			continue
		}
		seen[key] = true
		sql, args, err := insertSQL(t.name, v)
		if err != nil {
			return err
		}
		batch.Queue(sql, args...)
		summary.Inserted++
	}
	return m.tx.SendBatch(ctx, batch).Close()
}

type rowKey [2]string

func keyOf(t bundleTable, v row) (key rowKey) {
	for i, name := range t.keys {
		if text := param(v[name]); text != nil {
			key[i] = *text
		}
	}
	return key
}

// existing 一次查出哪些主鍵已經存在。
func (m *merger) existing(ctx context.Context, t bundleTable, rows []row) (map[rowKey]bool, error) {
	columns := [2][]string{}
	for _, v := range rows {
		key := keyOf(t, v)
		columns[0], columns[1] = append(columns[0], key[0]), append(columns[1], key[1])
	}
	second := "''"
	if len(t.keys) > 1 {
		second = t.keys[1]
	}
	// 表名與欄位都來自上面固定的清單，不是備份檔的內容。
	found, err := m.tx.Query(ctx, fmt.Sprintf(
		"SELECT %[1]s, %[2]s FROM %[3]s WHERE (%[1]s, %[2]s) IN (SELECT * FROM unnest($1::text[], $2::text[]))",
		t.keys[0], second, t.name), columns[0], columns[1])
	if err != nil {
		return nil, err
	}
	keys, err := pgx.CollectRows(found, func(r pgx.CollectableRow) (key rowKey, err error) {
		return key, r.Scan(&key[0], &key[1])
	})
	seen := make(map[rowKey]bool, len(keys))
	for _, key := range keys {
		seen[key] = true
	}
	return seen, err
}

// param 把 JSON 的值轉成資料庫參數，一律用文字傳入，由資料庫依欄位型別解讀，和 node-postgres 相同。
func param(v any) *string {
	switch x := v.(type) {
	case nil:
		return nil
	case map[string]any, []any:
		b, _ := json.Marshal(x)
		return new(string(b))
	}
	return new(jsText(v))
}
