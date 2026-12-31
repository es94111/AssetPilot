package userdata

import (
	"context"
	"encoding/json/jsontext"
	"errors"
	"fmt"
	"maps"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// restoreRows 在同一個交易裡依序補回每張表。內容邊讀邊寫，記憶體裡最多只有一批。
func restoreRows(ctx context.Context, tx pgx.Tx, scope ledger.Scope, files bundleReader) (map[string]*tableSummary, error) {
	if err := lockOwner(ctx, tx, scope.OwnerID); err != nil {
		return nil, err
	}
	if err := store.LockOwner(ctx, tx, "budgets", scope.OwnerID); err != nil { // 沒有唯一索引，靠 sameBudgets 檢查
		return nil, err
	}
	if !scope.Shared { // 共用帳本沒有發票
		if err := store.LockOwner(ctx, tx, "expense-invoices", scope.OwnerID); err != nil {
			return nil, err
		}
	}
	keys := map[string][]string{}
	for _, t := range append(dataTables[:len(dataTables):len(dataTables)], legacyTables...) {
		keys[t.name] = t.keys
	}
	m := merger{tx: tx, q: dbq.New(tx), scope: scope, tags: map[string]string{}, categories: map[string]string{}}
	if err := m.sameCategories(ctx, files); err != nil {
		return nil, err
	}
	out := map[string]*tableSummary{}
	for _, name := range restoreOrder {
		summary, err := m.table(ctx, bundleTable{name, keys[name]}, files)
		if err != nil {
			return nil, rejected(name, err)
		}
		out[name] = summary
	}
	// 照片在交易之後才還原，先確認清單讀得完，格式錯誤時整份都不寫入。
	_, err := files.each(attachmentsTable, photoColumns, func(row) error { return nil })
	return out, err
}

// rejected 說明資料庫為什麼不接受備份的內容，例如舊資料庫留下的無限大金額，或自己改過的檔案。
func rejected(table string, err error) error {
	pg, ok := errors.AsType[*pgconn.PgError](err)
	if !ok || !strings.HasPrefix(pg.Code, "22") && !strings.HasPrefix(pg.Code, "23") && pg.Code != "54000" { // 54000 是識別碼長到放不進索引
		return fmt.Errorf("還原 %s: %w", table, err)
	}
	reason := "內容不符合規定"
	if store.IsUnique(err) {
		reason = "和目前的資料重複"
	}
	if pg.ColumnName != "" {
		reason += "（" + pg.ColumnName + "）"
	}
	return bundleError(dataFile(table) + " 有一列" + reason + "，沒有還原任何資料")
}

// merger 把備份的資料列合併到目前的資料。
type merger struct {
	tx    pgx.Tx
	q     *dbq.Queries
	scope ledger.Scope
	tags  map[string]string // 備份的標籤 → 目前同名的標籤

	categories map[string]string // 備份的分類 → 目前同名的分類

	needAccount bool // 交易的帳戶不可以是 NULL，沒有帳戶時改寫空字串
}

// 每一批的上限。大小另外限制，每一列都很長時才不會放進太多。
const (
	batchRows  = 500
	batchBytes = 4 << 20
)

func (m *merger) table(ctx context.Context, t bundleTable, files bundleReader) (*tableSummary, error) {
	summary := &tableSummary{}
	names, err := m.q.UserDataColumns(ctx, t.name)
	if err != nil {
		return nil, err
	}
	columns := make(map[string]bool, len(names))
	for _, name := range names {
		columns[name] = true
	}
	if t.name == "transactions" {
		if m.needAccount, err = m.q.UserDataTransactionsNeedAccount(ctx); err != nil {
			return nil, err
		}
	}
	prepare := map[string]func(context.Context, row) (bool, error){
		invoicesTable: m.invoice, invoiceItemsTable: m.invoiceItem, tagsTable: m.tag, tagLinksTable: m.tagLink, "user_settings": m.settings,
		"categories": m.category,
	}[t.name]
	// 發票、品項與標籤的檢查會用到前一列寫入的結果，所以一列一列寫。
	oneByOne := prepare != nil && t.name != tagLinksTable && t.name != "categories"

	var batch []row
	size := 0
	flush := func() error {
		err := m.insert(ctx, t, batch, summary)
		batch, size = batch[:0], 0
		return err
	}
	count, err := files.each(t.name, columns, func(v row) error {
		if len(columns) == 0 { // 這個資料庫沒有舊版發票的資料表
			return nil
		}
		v["user_id"] = m.scope.OwnerID
		if prepare != nil {
			keep, err := prepare(ctx, v)
			if err != nil {
				return err
			}
			if !keep {
				summary.Skipped++
				return nil
			}
		}
		batch, size = append(batch, v), size+v.size()
		if oneByOne || len(batch) == batchRows || size >= batchBytes {
			return flush()
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	if len(columns) == 0 && count > 0 {
		return nil, bundleError("備份包含舊版雲端發票資料（" + t.name + "），但目前資料庫沒有相容資料表；已停止還原以避免遺失資料。請使用仍支援舊資料表的版本還原後再備份。")
	}
	if err := flush(); err != nil || summary.Inserted == 0 {
		return summary, err
	}
	return summary, m.clearLoose(ctx, t.name)
}

// insert 新增還沒有的資料列。主鍵已經存在就略過，不論是資料庫裡的，還是備份裡前面出現過的。
func (m *merger) insert(ctx context.Context, t bundleTable, rows []row, summary *tableSummary) error {
	if len(rows) == 0 {
		return nil
	}
	all := len(rows)
	rows, err := m.check(ctx, t.name, rows)
	if err != nil {
		return err
	}
	summary.Skipped += all - len(rows)
	seen, err := m.existing(ctx, t, rows)
	if err != nil {
		return err
	}
	taken := func(row) bool { return false }
	if t.name == "budgets" {
		if taken, err = m.sameBudgets(ctx, rows); err != nil {
			return err
		}
	}
	batch := &pgx.Batch{}
	for _, v := range rows {
		key := keyOf(t, v)
		if seen[key] {
			summary.Skipped++
			continue
		}
		if taken(v) {
			summary.Skipped, summary.Kept = summary.Skipped+1, summary.Kept+1
			continue
		}
		seen[key] = true
		sql, args := insertSQL(t.name, v)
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
	// 表名與欄位都來自固定的清單，不是備份檔的內容。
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
	case jsontext.Value:
		return new(string(x))
	}
	return new(jsText(v))
}

// size 估計一列占用的記憶體。
func (v row) size() (n int) {
	for name, value := range v {
		n += len(name) + 48
		switch x := value.(type) {
		case string:
			n += len(x)
		case jsontext.Value:
			n += len(x)
		}
	}
	return n
}

// insertSQL 只寫入備份裡有的欄位，其餘用資料表的預設值。較舊的備份會缺少後來新增的欄位。
// 欄位名稱由 rowReader 核對過，一定是資料表真正有的。
func insertSQL(table string, v row) (string, []any) {
	names := slices.Sorted(maps.Keys(v))
	marks, args := make([]string, len(names)), make([]any, len(names))
	for i, name := range names {
		marks[i], args[i] = fmt.Sprintf("$%d", i+1), param(v[name])
	}
	return "INSERT INTO " + table + " (" + strings.Join(names, ", ") + ") VALUES (" + strings.Join(marks, ", ") + ")", args
}
