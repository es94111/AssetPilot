package tags

import (
	"context"
	"fmt"
	"net/http"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// IDsForTransaction 對應 getTagIdsForTransaction。
func IDsForTransaction(ctx context.Context, db dbq.DBTX, ownerID, transactionID string) ([]string, error) {
	links, err := linksOf(ctx, db, ownerID, []string{transactionID})
	return append([]string{}, links[transactionID]...), err
}

func linksOf(ctx context.Context, db dbq.DBTX, ownerID string, transactionIDs []string) (map[string][]string, error) {
	rows, err := dbq.New(db).TagsLinks(ctx, dbq.TagsLinksParams{UserID: ownerID, TransactionIds: transactionIDs})
	if err != nil {
		return nil, err
	}
	out := map[string][]string{}
	for _, r := range rows {
		out[r.TransactionID] = append(out[r.TransactionID], r.TagID)
	}
	return out, nil
}

// ForTransactions 對應 getTagsForTransactions，以交易 ID 為鍵。沒有標籤的交易不在結果裡，
// 要輸出 [] 時直接用 map 取出的 nil 即可。
func ForTransactions(ctx context.Context, db dbq.DBTX, ownerID string, transactionIDs []string) (map[string][]Tag, error) {
	out := map[string][]Tag{}
	if len(transactionIDs) == 0 {
		return out, nil
	}
	rows, err := dbq.New(db).TagsForTransactions(ctx, dbq.TagsForTransactionsParams{UserID: ownerID, TransactionIds: transactionIDs})
	if err != nil {
		return nil, err
	}
	for _, r := range rows {
		out[r.TransactionID] = append(out[r.TransactionID], newTag(r.ID, r.Name, r.Color, r.IsActive))
	}
	return out, nil
}

// lockTransactions 鎖住交易，回傳每一筆能不能加標籤。不存在的交易不在結果裡。
func lockTransactions(ctx context.Context, tx pgx.Tx, ownerID string, transactionIDs []string) (map[string]bool, error) {
	rows, err := dbq.New(tx).TagsLockTransactions(ctx, dbq.TagsLockTransactionsParams{UserID: ownerID, Ids: transactionIDs})
	if err != nil {
		return nil, err
	}
	out := make(map[string]bool, len(rows))
	for _, r := range rows {
		out[r.ID] = Taggable(r.Type) && (r.IsFxFee == nil || *r.IsFxFee != 1)
	}
	return out, nil
}

// lockTags 擋住同時進行的刪除與停用，直到交易結束，回傳查到的標籤與啟用狀態。
func lockTags(ctx context.Context, tx pgx.Tx, ownerID string, tagIDs []string) (map[string]bool, error) {
	rows, err := dbq.New(tx).TagsLockState(ctx, dbq.TagsLockStateParams{UserID: ownerID, Ids: tagIDs})
	if err != nil {
		return nil, err
	}
	out := make(map[string]bool, len(rows))
	for _, r := range rows {
		out[r.ID] = r.IsActive != 0
	}
	return out, nil
}

// SetForTransaction 對應 setTransactionTags：把一筆交易的標籤換成 rawIDs，回傳去除重複後的清單。
// 已經加上、後來停用的標籤可以保留，但不能新加。
func SetForTransaction(ctx context.Context, tx pgx.Tx, ownerID, transactionID string, rawIDs []string, nowMS int64) ([]string, error) {
	wanted := DedupeIDs(rawIDs)
	if len(wanted) > MaxPerTransaction {
		return nil, limitExceeded()
	}
	taggable, err := lockTransactions(ctx, tx, ownerID, []string{transactionID})
	if err != nil {
		return nil, err
	}
	if ok, found := taggable[transactionID]; !found {
		return nil, notFound("交易不存在")
	} else if !ok {
		return nil, &Error{Status: http.StatusUnprocessableEntity, Message: "標籤僅支援收入與支出交易", Code: "TagUnsupportedType"}
	}
	current, err := IDsForTransaction(ctx, tx, ownerID, transactionID)
	if err != nil {
		return nil, err
	}
	active, err := lockTags(ctx, tx, ownerID, slices.Concat(current, wanted))
	if err != nil {
		return nil, err
	}
	added, kept := split(wanted, current)
	if err := checkUsable(active, added, true); err != nil {
		return nil, err
	}
	if err := checkUsable(active, kept, false); err != nil {
		return nil, err
	}
	q := dbq.New(tx)
	if removed, _ := split(current, wanted); len(removed) > 0 {
		if err := q.TagsRemoveLinks(ctx, dbq.TagsRemoveLinksParams{UserID: ownerID, TransactionID: transactionID, TagIds: removed}); err != nil {
			return nil, err
		}
	}
	if len(added) == 0 {
		return wanted, nil
	}
	return wanted, q.TagsInsertLinks(ctx, dbq.TagsInsertLinksParams{TransactionID: transactionID, TagIds: added, UserID: ownerID, NowMs: nowMS})
}

// split 把 ids 分成不在 known 裡的與在 known 裡的。
func split(ids, known []string) (missing, present []string) {
	for _, id := range ids {
		if slices.Contains(known, id) {
			present = append(present, id)
		} else {
			missing = append(missing, id)
		}
	}
	return missing, present
}

// BatchResult 是批次修改的結果。Skipped 是不能加標籤或超過上限而略過的交易。
type BatchResult struct {
	Changed int
	Skipped []string
}

// BatchChange 對應 batchChangeTags。add 為 true 時新增標籤，否則移除。
// 兩個清單都要先經過 DedupeIDs。Changed 在新增時是關聯數，移除時是交易數，和 Node 相同。
func BatchChange(ctx context.Context, tx pgx.Tx, ownerID string, transactionIDs, tagIDs []string, add bool, nowMS int64) (BatchResult, error) {
	out := BatchResult{Skipped: []string{}}
	if len(tagIDs) == 0 {
		return out, &Error{Status: http.StatusBadRequest, Message: "未選擇任何標籤", Code: "ValidationError"}
	}
	taggable, err := lockTransactions(ctx, tx, ownerID, transactionIDs)
	if err != nil {
		return out, err
	}
	active, err := lockTags(ctx, tx, ownerID, tagIDs)
	if err != nil {
		return out, err
	}
	if err := checkUsable(active, tagIDs, add); err != nil {
		return out, err
	}
	links, err := linksOf(ctx, tx, ownerID, transactionIDs)
	if err != nil {
		return out, err
	}
	q := dbq.New(tx)
	for _, id := range transactionIDs {
		ok, found := taggable[id]
		if !found {
			return out, notFound("交易不存在")
		}
		added, _ := split(tagIDs, links[id])
		switch {
		case !ok, add && len(links[id])+len(added) > MaxPerTransaction:
			out.Skipped = append(out.Skipped, id)
		case !add:
			if err := q.TagsRemoveLinks(ctx, dbq.TagsRemoveLinksParams{UserID: ownerID, TransactionID: id, TagIds: tagIDs}); err != nil {
				return out, err
			}
			out.Changed++
		case len(added) > 0:
			if err := q.TagsInsertLinks(ctx, dbq.TagsInsertLinksParams{TransactionID: id, TagIds: added, UserID: ownerID, NowMs: nowMS}); err != nil {
				return out, err
			}
			out.Changed += len(added)
		}
	}
	return out, nil
}

// DeleteLinks 對應 deleteLinksForTransactions，刪除交易時一起呼叫。
func DeleteLinks(ctx context.Context, tx pgx.Tx, ownerID string, transactionIDs []string) error {
	return dbq.New(tx).TagsDeleteTransactionLinks(ctx, dbq.TagsDeleteTransactionLinksParams{UserID: ownerID, TransactionIds: transactionIDs})
}

// Filter 對應 buildTagFilter，產生接在 WHERE 後面的條件，交易資料表的別名必須是 t。
//
// position 是這個條件的參數編號，例如前面已有 3 個參數就傳 4。tagIDs 不是空的時會用掉一個參數，
// 要把回傳的 args 接到參數清單後面。tagIDs 要先經過 DedupeIDs。
func Filter(tagIDs []string, mode Mode, position int) (sql string, args []any) {
	if len(tagIDs) == 0 {
		return "", nil
	}
	const from = `FROM transaction_tag_links l WHERE l.transaction_id = t.id AND l.user_id = t.user_id AND l.tag_id = ANY(`
	if mode == ModeAll {
		return fmt.Sprintf(` AND (SELECT COUNT(DISTINCT l.tag_id) %s$%d::text[])) = %d`, from, position, len(tagIDs)), []any{tagIDs}
	}
	return fmt.Sprintf(` AND EXISTS (SELECT 1 %s$%d::text[]))`, from, position), []any{tagIDs}
}
