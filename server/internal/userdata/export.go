package userdata

import (
	"bufio"
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"os"
	"strconv"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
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
	file     *os.File // 用完要關閉
	size     int64
	filename string
	rows     int
}

// exportBundle 對應 GET /api/account/data-bundle。
func (h handlers) exportBundle(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	done, err := core.Shared(h.d, newTurns).take(r.Context(), id.ActorID) // 每個人最多一份進行中的暫存檔
	if err != nil {
		return nil, err
	}
	defer done()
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
		ByteSize int64  `json:"byteSize"`
		Filename string `json:"filename"`
		Rows     int    `json:"rows"`
	}{b.size, b.filename, b.rows})
	return &httpapi.Response{
		Status: http.StatusOK,
		Header: http.Header{
			"Content-Type":        {"application/zip"},
			"Content-Disposition": {`attachment; filename="` + b.filename + `"`},
			"Content-Length":      {strconv.FormatInt(b.size, 10)},
		},
		Stream: func(w http.ResponseWriter) error {
			defer func() { _ = b.file.Close() }()
			_, err := io.Copy(w, b.file)
			return err
		},
	}, nil
}

// buildBundle 對應 exportUserBundle。
func (h handlers) buildBundle(ctx context.Context, id auth.Identity, ledgerID string) (out bundle, err error) {
	scope, err := bundleScope(ctx, h.d, id, ledgerID)
	if err != nil {
		return bundle{}, err
	}
	now := h.d.Now()
	w, err := newBundleWriter(now)
	if err != nil {
		return bundle{}, err
	}
	defer func() {
		_ = w.scratch.Close()
		if err != nil {
			_ = w.out.Close()
		}
	}()
	var counts []tableCount
	var photos []attachments.Row
	err = h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		if err := recheckBundleOwner(ctx, tx, id.ActorID, scope, false); err != nil {
			return err
		}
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
			rows := 0
			if err := w.add(dataFile(t.name), func(out io.Writer) (err error) {
				rows, err = writeTable(ctx, tx, out, t.name, scope.OwnerID)
				return err
			}); err != nil {
				return err
			}
			counts = append(counts, tableCount{t.name, rows})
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
		if err := w.addBytes(photoFolder+row.ID, photo.Body); err != nil {
			return bundle{}, err
		}
		files++
	}
	counts = append(counts, tableCount{"attachment_files", files})

	manifest, err := buildManifest(usertime.ISO(now), scope, counts)
	if err != nil {
		return bundle{}, err
	}
	if err := w.addBytes("manifest.json", manifest); err != nil {
		return bundle{}, err
	}
	out.file = w.out
	for _, c := range counts {
		out.rows += c.rows
	}
	out.filename = fmt.Sprintf("assetpilot-backup-%s-%s.zip", textx.Slice(scope.OwnerID, 8), now.UTC().Format("20060102150405"))
	out.size, err = w.finish()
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

// writeTable 把一張表裡屬於這個人的資料逐列寫成 JSON 陣列，欄位順序與數字格式和 Node 相同。
func writeTable(ctx context.Context, tx pgx.Tx, w io.Writer, table, ownerID string) (int, error) {
	rows, err := tx.Query(ctx, "SELECT * FROM "+pgx.Identifier{table}.Sanitize()+" WHERE user_id = $1", ownerID)
	if err != nil {
		return 0, err
	}
	defer rows.Close()
	var names [][]byte
	for _, f := range rows.FieldDescriptions() {
		name, err := jsontext.AppendQuote(nil, f.Name)
		if err != nil {
			return 0, err
		}
		names = append(names, append(name, ':'))
	}
	out := bufio.NewWriterSize(w, 64<<10)
	_ = out.WriteByte('[') // bufio 會記住寫入錯誤，最後由 Flush 回傳
	n := 0
	var line []byte
	for ; rows.Next(); n++ {
		values, err := rows.Values()
		if err != nil {
			return 0, err
		}
		line = line[:0]
		if n > 0 {
			line = append(line, ',')
		}
		line = append(line, '{')
		for i, v := range values {
			if i > 0 {
				line = append(line, ',')
			}
			if line, err = appendValue(append(line, names[i]...), v); err != nil {
				return 0, fmt.Errorf("%s 的 %s 無法匯出: %w", table, names[i], err)
			}
		}
		_, _ = out.Write(append(line, '}'))
	}
	_ = out.WriteByte(']')
	return n, errors.Join(rows.Err(), out.Flush())
}

// appendValue 對應 Node 讀取資料庫後再 JSON.stringify：BIGINT 與 NUMERIC 都是 JavaScript 數字。
// JavaScript 數字放不下的改寫成文字，還原時由資料庫依欄位型別解讀，才會和原本的值相同。
func appendValue(out []byte, v any) ([]byte, error) {
	switch x := v.(type) {
	case nil:
		return append(out, "null"...), nil
	case string:
		return jsontext.AppendQuote(out, x)
	case bool:
		return strconv.AppendBool(out, x), nil
	case int64:
		if x < -1<<53 || x > 1<<53 {
			return jsontext.AppendQuote(out, strconv.FormatInt(x, 10))
		}
		return append(out, store.JSNumber(float64(x))...), nil
	case float64: // 從 SQLite 搬來的資料庫，整數欄位是 double precision
		if math.IsNaN(x) || math.IsInf(x, 0) {
			return append(out, "null"...), nil
		}
		return append(out, store.JSNumber(x)...), nil
	case pgtype.Numeric:
		return appendNumeric(out, x)
	}
	return out, fmt.Errorf("不支援的型別 %T", v)
}

func appendNumeric(out []byte, x pgtype.Numeric) ([]byte, error) {
	if !x.NaN && x.InfinityModifier == pgtype.Finite {
		if f, err := x.Float64Value(); err == nil { // 太大時會失敗
			number := store.JSNumber(f.Float64)
			if x.Int.BitLen() < 50 { // 15 位以內一定不會失真
				return append(out, number...), nil
			}
			same, _, err := apd.NewFromString(string(number))
			if err == nil && same.Cmp(apd.NewWithBigInt(new(apd.BigInt).SetMathBigInt(x.Int), x.Exp)) == 0 {
				return append(out, number...), nil
			}
		}
	}
	text, err := x.Value()
	if err != nil {
		return out, err
	}
	return jsontext.AppendQuote(out, fmt.Sprint(text))
}
