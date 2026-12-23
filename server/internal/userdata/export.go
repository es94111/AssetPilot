package userdata

import (
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"net/http"
	"os"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// tableCount 是 manifest 的 counts，用清單保留表的順序。
type tableCount struct {
	name string
	rows int
}

type bundle struct {
	body     []byte
	filename string
	rows     int
	scope    ledger.Scope
}

// exportBundle 對應 GET /api/account/data-bundle。
func (h handlers) exportBundle(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	b, err := h.buildBundle(r.Context(), id, apitoken.RequestedLedgerID(r, nil))
	var denied bundleError
	if errors.As(err, &denied) {
		// Node 在這裡一律回 500，不分是不是權限問題。
		return nil, httpapi.RejectBody(http.StatusInternalServerError, struct {
			Error   string `json:"error"`
			Message string `json:"message"`
		}{"完整備份匯出失敗", denied.Error()})
	}
	if err != nil {
		return nil, err
	}
	h.writeAudit(r, id, "export_data_bundle", "success", struct {
		ByteSize int    `json:"byteSize"`
		Filename string `json:"filename"`
		Rows     int    `json:"rows"`
	}{len(b.body), b.filename, b.rows})
	resp := httpapi.Bytes(http.StatusOK, "application/zip", b.body)
	resp.Header.Set("Content-Disposition", `attachment; filename="`+b.filename+`"`)
	resp.Header.Set("Content-Length", strconv.Itoa(len(b.body)))
	return resp, nil
}

// buildBundle 對應 exportUserBundle。
func (h handlers) buildBundle(ctx context.Context, id auth.Identity, ledgerID string) (bundle, error) {
	scope, err := bundleScope(ctx, h.d, id, ledgerID)
	if err != nil {
		return bundle{}, err
	}
	now := h.d.Now()
	w := newBundleWriter(now)
	var counts []tableCount
	var photos []attachments.Row
	err = h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		tables := append([]bundleTable{}, dataTables...)
		for _, t := range legacyTables {
			exists, err := dbq.New(tx).UserDataTableExists(ctx, t.name)
			if err != nil {
				return err
			}
			if exists {
				tables = append(tables, t)
			}
		}
		for _, t := range append(tables, bundleTable{name: attachmentsTable}) {
			body, rows, err := tableJSON(ctx, tx, t.name, scope.OwnerID)
			if err != nil {
				return err
			}
			counts = append(counts, tableCount{t.name, rows})
			if err := w.add("data/"+t.name+".json", body); err != nil {
				return err
			}
		}
		photos, err = attachments.ForUser(ctx, tx, scope.OwnerID)
		return err
	})
	if err != nil {
		return bundle{}, err
	}

	files := 0
	for _, row := range photos {
		photo, err := attachments.From(h.d).Read(ctx, row)
		if ctx.Err() != nil {
			return bundle{}, ctx.Err()
		}
		if err != nil {
			continue // 照片檔不見了或儲存空間連不上時只保留資料列，不讓整份備份失敗
		}
		if err := w.add("attachments/"+row.ID, photo.Body); err != nil {
			return bundle{}, err
		}
		files++
	}
	counts = append(counts, tableCount{"attachment_files", files})

	manifest, err := buildManifest(usertime.ISO(now), scope, counts)
	if err != nil {
		return bundle{}, err
	}
	if err := w.add("manifest.json", manifest); err != nil {
		return bundle{}, err
	}
	out := bundle{scope: scope}
	for _, c := range counts {
		out.rows += c.rows
	}
	out.filename = fmt.Sprintf("assetpilot-backup-%s-%s.zip", textx.Slice(scope.OwnerID, 8), now.UTC().Format("20060102150405"))
	out.body, err = w.finish()
	return out, err
}

// buildManifest 的縮排與欄位順序和 JSON.stringify(manifest, null, 2) 相同。
func buildManifest(exportedAt string, scope ledger.Scope, counts []tableCount) ([]byte, error) {
	tables := []byte{'{'}
	for i, c := range counts {
		if i > 0 {
			tables = append(tables, ',')
		}
		tables = fmt.Appendf(tables, "%q:%d", c.name, c.rows)
	}
	return json.Marshal(struct {
		Format     string         `json:"format"`
		Version    int            `json:"version"`
		ExportedAt string         `json:"exportedAt"`
		AppVersion string         `json:"appVersion"`
		UserID     string         `json:"userId"`
		LedgerID   string         `json:"ledgerId"`
		Counts     jsontext.Value `json:"counts"`
	}{bundleFormat, bundleVersion, exportedAt, appVersion(), scope.OwnerID, scope.LedgerID, append(tables, '}')}, jsontext.WithIndent("  "))
}

// appVersion 讀取執行目錄的 changelog.json，映像內是 /app/changelog.json。讀不到時是空字串。
func appVersion() string {
	var v struct {
		Current string `json:"currentVersion"`
	}
	if b, err := os.ReadFile("changelog.json"); err != nil || json.Unmarshal(b, &v) != nil {
		return ""
	}
	return v.Current
}

// tableJSON 把一張表裡屬於這個人的資料轉成 JSON 陣列，欄位順序與數字格式和 Node 相同。
func tableJSON(ctx context.Context, tx pgx.Tx, table, ownerID string) ([]byte, int, error) {
	rows, err := tx.Query(ctx, "SELECT * FROM "+pgx.Identifier{table}.Sanitize()+" WHERE user_id = $1", ownerID)
	if err != nil {
		return nil, 0, err
	}
	defer rows.Close()
	var names [][]byte
	for _, f := range rows.FieldDescriptions() {
		name, err := jsontext.AppendQuote(nil, f.Name)
		if err != nil {
			return nil, 0, err
		}
		names = append(names, append(name, ':'))
	}
	out, n := []byte{'['}, 0
	for ; rows.Next(); n++ {
		values, err := rows.Values()
		if err != nil {
			return nil, 0, err
		}
		if n > 0 {
			out = append(out, ',')
		}
		out = append(out, '{')
		for i, v := range values {
			if i > 0 {
				out = append(out, ',')
			}
			if out, err = appendValue(append(out, names[i]...), v); err != nil {
				return nil, 0, fmt.Errorf("%s 的 %s 無法匯出: %w", table, names[i], err)
			}
		}
		out = append(out, '}')
	}
	return append(out, ']'), n, rows.Err()
}

// appendValue 對應 Node 讀取資料庫後再 JSON.stringify：BIGINT 與 NUMERIC 都是 JavaScript 數字。
func appendValue(out []byte, v any) ([]byte, error) {
	switch x := v.(type) {
	case nil:
		return append(out, "null"...), nil
	case string:
		return jsontext.AppendQuote(out, x)
	case bool:
		return strconv.AppendBool(out, x), nil
	case int64:
		return append(out, store.JSNumber(float64(x))...), nil
	case pgtype.Numeric:
		f, err := x.Float64Value()
		return append(out, store.JSNumber(f.Float64)...), err
	}
	return out, fmt.Errorf("不支援的型別 %T", v)
}
