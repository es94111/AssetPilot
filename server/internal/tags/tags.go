package tags

import (
	"cmp"
	"context"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// Tag 對應 TagDto。
type Tag struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Color    string `json:"color"`
	IsActive bool   `json:"isActive"`
}

func newTag(id, name, color string, active int64) Tag {
	return Tag{ID: id, Name: name, Color: cmp.Or(color, DefaultColor), IsActive: active != 0}
}

// Usage 是標籤與使用它的交易筆數。
type Usage struct {
	Tag
	UsageCount int64 `json:"usageCount"`
}

// List 對應 listTags。
func List(ctx context.Context, db dbq.DBTX, ownerID string) ([]Usage, error) {
	rows, err := dbq.New(db).TagsList(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	out := make([]Usage, len(rows))
	for i, r := range rows {
		out[i] = Usage{newTag(r.ID, r.Name, r.Color, r.IsActive), r.UsageCount}
	}
	return out, nil
}

// FindByName 對應 findTagByName，沒有時回傳 nil。
func FindByName(ctx context.Context, db dbq.DBTX, ownerID, name string) (*Tag, error) {
	r, err := dbq.New(db).TagsByNameKey(ctx, dbq.TagsByNameKeyParams{UserID: ownerID, NameKey: NameKey(name)})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return new(newTag(r.ID, r.Name, r.Color, r.IsActive)), nil
}

// Create 對應 createTag。name 與 color 要先用 ValidateName、NewColor 檢查。
//
// 名稱重複由資料庫的唯一索引判斷，回傳 TagNameDuplicate 之後呼叫端的交易仍然可以繼續使用。
func Create(ctx context.Context, tx pgx.Tx, ownerID, name, color string, nowMS int64) (Tag, error) {
	if err := store.HoldOwner(ctx, tx, ownerID); err != nil {
		return Tag{}, err
	}
	id := ids.New()
	n, err := dbq.New(tx).TagsInsert(ctx, dbq.TagsInsertParams{
		ID: id, UserID: ownerID, Name: name, NameKey: NameKey(name), Color: color, NowMs: nowMS,
	})
	if err != nil {
		return Tag{}, err
	}
	if n == 0 {
		return Tag{}, duplicate()
	}
	return Tag{ID: id, Name: name, Color: color, IsActive: true}, nil
}

// FindOrCreate 依名稱找出標籤，沒有的建立起來，回傳 NameKey 對應的識別碼，包含已停用的。給匯入用，名稱可以重複。
//
// 名稱要先用 ParseCell 整理過。同時有人建立同名標籤時用對方建立的那一個。
func FindOrCreate(ctx context.Context, tx pgx.Tx, ownerID string, names []string, nowMS int64) (map[string]string, error) {
	var in dbq.TagsInsertManyParams
	seen := map[string]bool{}
	for _, name := range names {
		if seen[name] { // 同樣的寫法只整理一次
			continue
		}
		seen[name] = true
		if key := NameKey(name); !seen["\x00"+key] {
			seen["\x00"+key] = true
			in.Ids, in.Names, in.NameKeys = append(in.Ids, ids.New()), append(in.Names, name), append(in.NameKeys, key)
		}
	}
	found := make(map[string]string, len(in.Ids))
	if len(in.Ids) == 0 {
		return found, nil
	}
	in.UserID, in.Color, in.NowMs = ownerID, DefaultColor, nowMS
	q := dbq.New(tx)
	if err := q.TagsInsertMany(ctx, in); err != nil {
		return nil, err
	}
	rows, err := q.TagsByNameKeys(ctx, dbq.TagsByNameKeysParams{UserID: ownerID, NameKeys: in.NameKeys})
	for _, t := range rows {
		found[t.NameKey] = t.ID
	}
	return found, err
}

// Patch 是要修改的欄位，nil 代表不變。
type Patch struct {
	Name     *string
	Color    *string
	IsActive *bool
}

// Update 對應 updateTag。回傳 TagNameDuplicate 時交易已經作廢，呼叫端只能還原。
func Update(ctx context.Context, tx pgx.Tx, ownerID, id string, patch Patch, nowMS int64) (Tag, error) {
	in := dbq.TagsUpdateParams{ID: id, UserID: ownerID, Name: patch.Name, Color: patch.Color, NowMs: nowMS}
	if patch.Name != nil {
		in.NameKey = new(NameKey(*patch.Name))
	}
	if patch.IsActive != nil {
		in.IsActive = new(int64(0))
		if *patch.IsActive {
			*in.IsActive = 1
		}
	}
	r, err := dbq.New(tx).TagsUpdate(ctx, in)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return Tag{}, notFound("標籤不存在")
	case store.IsUnique(err):
		return Tag{}, duplicate()
	case err != nil:
		return Tag{}, err
	}
	return Tag{ID: r.ID, Name: r.Name, Color: r.Color, IsActive: r.IsActive != 0}, nil
}

// Delete 對應 deleteTag：刪除標籤與它的關聯，不影響交易。回傳移除的關聯數。
func Delete(ctx context.Context, tx pgx.Tx, ownerID, id string) (int64, error) {
	q := dbq.New(tx)
	// 先鎖標籤再刪關聯。順序和 SetForTransaction 相同，不會互相等待，也不會留下指向已刪除標籤的關聯。
	_, err := q.TagsLockForDelete(ctx, dbq.TagsLockForDeleteParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, notFound("標籤不存在")
	}
	if err != nil {
		return 0, err
	}
	n, err := q.TagsDeleteLinks(ctx, dbq.TagsDeleteLinksParams{TagID: id, UserID: ownerID})
	if err != nil {
		return 0, err
	}
	return n, q.TagsDelete(ctx, dbq.TagsDeleteParams{ID: id, UserID: ownerID})
}

// AssertUsable 對應 assertTagsUsable：標籤都要屬於這個帳本，requireActive 為 true 時還要是啟用狀態。
// ids 要先經過 DedupeIDs。這裡只讀取、不上鎖，寫入關聯的函式會自己再檢查一次。
func AssertUsable(ctx context.Context, db dbq.DBTX, ownerID string, ids []string, requireActive bool) error {
	if len(ids) == 0 {
		return nil
	}
	rows, err := dbq.New(db).TagsState(ctx, dbq.TagsStateParams{UserID: ownerID, Ids: ids})
	if err != nil {
		return err
	}
	active := make(map[string]bool, len(rows))
	for _, r := range rows {
		active[r.ID] = r.IsActive != 0
	}
	return checkUsable(active, ids, requireActive)
}

// checkUsable 的 active 是查到的標籤與啟用狀態。
func checkUsable(active map[string]bool, ids []string, requireActive bool) error {
	for _, id := range ids {
		if _, ok := active[id]; !ok {
			return &Error{Status: http.StatusBadRequest, Message: "標籤不存在或無權限", Code: "TagNotFound"}
		}
	}
	for _, id := range ids {
		if requireActive && !active[id] {
			return &Error{Status: http.StatusConflict, Message: "標籤已停用，無法新增至交易", Code: "TagDisabled"}
		}
	}
	return nil
}
