// Package userdefaults 建立與補回新使用者的預設資料，對應 lib/userDefaults.ts。
package userdefaults

import (
	"context"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// Today 對應 todayStr：伺服器當地的日期。now 用 d.Now()，日期依 now 自己的時區計算。
func Today(now time.Time) string { return now.Format(time.DateOnly) }

// CategoryKey 對應 categoryDefaultKey，是 deleted_defaults 記錄已刪除預設分類的鍵。
// 父分類的 parent 傳空字串。
func CategoryKey(kind, parent, name string) string {
	if parent == "" {
		return kind + ":" + name
	}
	return kind + ":" + parent + ":" + name
}

// Create 對應 createDefaultsForUser，在呼叫端的交易裡建立一本帳的內容，加上只屬於個人的設定。
//
// 分類沒有唯一索引，重複呼叫會產生重複的分類。請在新增 users 資料列的同一個交易裡呼叫一次，
// 兩個請求同時建立同一個使用者時，users 的主鍵會擋下其中一個。
func Create(ctx context.Context, tx pgx.Tx, userID string, now time.Time) error {
	q, ms := dbq.New(tx), now.UnixMilli()
	if err := CreateLedger(ctx, tx, userID, now); err != nil {
		return err
	}
	if err := q.UserdefaultsInsertUserSettings(ctx, dbq.UserdefaultsInsertUserSettingsParams{UserID: userID, UpdatedAt: &ms}); err != nil {
		return err
	}
	if err := q.UserdefaultsInsertExchangeRateSettings(ctx, dbq.UserdefaultsInsertExchangeRateSettingsParams{UserID: userID, UpdatedAt: &ms}); err != nil {
		return err
	}
	return q.UserdefaultsInsertStockSettings(ctx, dbq.UserdefaultsInsertStockSettingsParams{UserID: userID, UpdatedAt: &ms})
}

// CreateLedger 建立一本新帳的內容：預設分類與「現金」帳戶。沒有帳戶時，手機連第一筆都存不了。
//
// ownerID 是資料擁有者，在新增帳本的同一個交易裡呼叫一次，原因和 Create 相同。
// 共用帳本不建立個人設定，讀取時一直都用預設值。
func CreateLedger(ctx context.Context, tx pgx.Tx, ownerID string, now time.Time) error {
	batch := newBatch(ownerID, 0)
	for _, group := range defaultsOf(ownerID, nil) {
		for _, parent := range group.parents {
			parentID := batch.add(group.kind, "", parent.category)
			for _, child := range parent.children {
				batch.add(group.kind, parentID, child)
			}
		}
	}
	q := dbq.New(tx)
	if err := q.UserdefaultsInsertCategories(ctx, batch.rows); err != nil {
		return err
	}
	return q.UserdefaultsInsertCashAccount(ctx, dbq.UserdefaultsInsertCashAccountParams{
		ID: ids.New(), UserID: ownerID, CreatedAt: new(Today(now)), UpdatedAt: new(now.UnixMilli()),
	})
}

// defaultsOf 選出這個資料擁有者用哪一組。補回時 has 說目前有沒有這個父分類，沒有內容的新帳本給 nil。
//
// v8.5.0 以前的共用帳本是空的，按「恢復預設」會得到個人的那一組。這些帳本繼續用同一組，不要變成兩組混在一起。
func defaultsOf(ownerID string, has func(kind, name string) bool) []categoryGroup {
	if !strings.HasPrefix(ownerID, store.LedgerOwnerPrefix) {
		return defaultCategories
	}
	count := func(groups []categoryGroup) (n int) {
		for _, group := range groups {
			for _, parent := range group.parents {
				if has != nil && has(group.kind, parent.name) {
					n++
				}
			}
		}
		return n
	}
	if count(defaultCategories) > count(sharedCategories) {
		return defaultCategories
	}
	return sharedCategories
}

// Backfill 對應 backfillDefaultsForUser，補回缺少的預設分類並回傳新增筆數。
// 使用者刪除過的預設分類不會補回，父分類被刪除時子分類也一併略過。
//
// 會先取得這個使用者的 "categories" 鎖再讀取，同時登入兩次不會補出重複的分類。
func Backfill(ctx context.Context, tx pgx.Tx, userID string) (int, error) {
	if err := store.LockOwner(ctx, tx, "categories", userID); err != nil {
		return 0, err
	}
	return backfill(ctx, tx, userID)
}

func backfill(ctx context.Context, tx pgx.Tx, userID string) (int, error) {
	q := dbq.New(tx)
	keys, err := q.UserdefaultsDeletedKeys(ctx, userID)
	if err != nil {
		return 0, err
	}
	deleted := map[string]bool{}
	for _, key := range keys {
		deleted[key] = true
	}
	rows, err := q.UserdefaultsCategories(ctx, userID)
	if err != nil {
		return 0, err
	}
	type slot struct{ kind, parentID, name string }
	existing, last := map[slot]string{}, int64(0)
	for i, row := range rows {
		if i == 0 || row.SortOrder > last {
			last = row.SortOrder
		}
		kind := row.Type
		if row.ParentID != "" {
			kind = "" // Node 找子分類時不看收支類型
		}
		if key := (slot{kind, row.ParentID, row.Name}); existing[key] == "" {
			existing[key] = row.ID
		}
	}
	batch := newBatch(userID, last)
	for _, group := range defaultsOf(userID, func(kind, name string) bool { return existing[slot{kind, "", name}] != "" }) {
		for _, parent := range group.parents {
			if deleted[CategoryKey(group.kind, "", parent.name)] {
				continue
			}
			parentID := existing[slot{group.kind, "", parent.name}]
			if parentID == "" {
				parentID = batch.add(group.kind, "", parent.category)
			}
			for _, child := range parent.children {
				if !deleted[CategoryKey(group.kind, parent.name, child.name)] && existing[slot{"", parentID, child.name}] == "" {
					batch.add(group.kind, parentID, child)
				}
			}
		}
	}
	if len(batch.rows.Ids) == 0 {
		return 0, nil
	}
	return len(batch.rows.Ids), q.UserdefaultsInsertCategories(ctx, batch.rows)
}

type categoryBatch struct {
	rows  dbq.UserdefaultsInsertCategoriesParams
	order int64
}

func newBatch(userID string, last int64) *categoryBatch {
	return &categoryBatch{rows: dbq.UserdefaultsInsertCategoriesParams{UserID: userID}, order: last}
}

// add 排入一筆分類並回傳它的 ID。
func (b *categoryBatch) add(kind, parentID string, c category) string {
	b.order++
	id, r := ids.New(), &b.rows
	r.Ids = append(r.Ids, id)
	r.Names = append(r.Names, c.name)
	r.Types = append(r.Types, kind)
	r.Colors = append(r.Colors, c.color)
	r.SortOrders = append(r.SortOrders, b.order)
	r.ParentIds = append(r.ParentIds, parentID)
	return id
}
