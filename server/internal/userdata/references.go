package userdata

import (
	"context"
	"fmt"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// onMissing 決定目標不屬於這個帳本時怎麼處理。
type onMissing int

const (
	clearNull  onMissing = iota // 清成 NULL
	clearEmpty                  // 清成空字串
	required                    // 一定要有目標，空白也略過整列
	// keepDeleted 用於保留歷史的欄位。目標已經刪除時照原樣保留，屬於別人時略過整列。
	keepDeleted
)

// reference 是一個指向其他資料的欄位。
type reference struct {
	column, table string
	missing       onMissing
}

// references 列出備份裡每一個指向其他資料的欄位，還原時逐一核對目標屬於同一個擁有者。
//
// 備份檔是使用者上傳的，識別碼可以填別人的。目標可以是資料庫已經有的，或同一份備份剛寫入的，
// 所以被指到的表要先還原，見 restoreOrder。指向自己這張表的欄位在整張表寫完後才核對。
//
// 新增 *_id 欄位卻沒有列在這裡或 otherIDs 時，TestEveryReferenceIsChecked 會失敗。
var references = map[string][]reference{
	"categories": {{"parent_id", "categories", clearEmpty}},
	"accounts":   {{"linked_bank_id", "accounts", clearEmpty}},
	// 付款帳戶可能早就刪除，摘要另外存有當時的名稱。
	"credit_card_repayment_summaries": {{"from_account_id", "accounts", keepDeleted}},
	// 分類或帳戶刪除後，固定收支與定期定額到期時會停下，請使用者重新選擇。清空的話會照常入帳。
	"recurring": {{"category_id", "categories", keepDeleted}, {"account_id", "accounts", keepDeleted}},
	"transactions": {
		{"category_id", "categories", clearNull}, {"account_id", "accounts", clearNull}, {"transfer_to_account_id", "accounts", clearEmpty},
		{"source_recurring_id", "recurring", clearEmpty}, {"repayment_summary_id", "credit_card_repayment_summaries", clearEmpty},
		{"linked_id", "transactions", clearEmpty},
		{"to_account_id", "accounts", clearNull}, // 只有從 SQLite 搬來的資料庫才有，已經沒有人使用
	},
	tagLinksTable: {{"transaction_id", "transactions", required}, {"tag_id", tagsTable, required}},
	// 沒有分類代表總預算，不能把別的預算清成總預算。分類刪除後預算仍然保留，畫面顯示「—」。
	"budgets":         {{"category_id", "categories", keepDeleted}},
	"stocks":          {{"account_id", "accounts", clearEmpty}},
	"stock_dividends": {{"stock_id", "stocks", required}, {"account_id", "accounts", clearEmpty}},
	"stock_recurring": {{"stock_id", "stocks", required}, {"account_id", "accounts", keepDeleted}},
	"stock_transactions": {
		{"stock_id", "stocks", required}, {"account_id", "accounts", clearEmpty},
		{"linked_dividend_id", "stock_dividends", clearEmpty}, {"recurring_plan_id", "stock_recurring", clearEmpty},
	},
	attachmentsTable:  {{"transaction_id", "transactions", required}},
	"invoice_imports": {{"carrier_id", "invoice_carriers", required}, {"transaction_id", "transactions", clearEmpty}},
}

// otherIDs 是名稱以 _id 結尾、但不在 references 的欄位，以及原因。
var otherIDs = map[string]string{
	invoicesTable + ".transaction_id":  "merger.invoice 另外確認是還沒有發票的台幣支出",
	invoicesTable + ".seller_id":       "店家的統一編號",
	invoiceItemsTable + ".invoice_id":  "merger.invoiceItem",
	invoiceItemsTable + ".category_id": "merger.invoiceItem 另外確認是支出分類",
}

// restoreOrder 是還原的順序，被指到的表在前面。匯出仍照 dataTables 的順序。
var restoreOrder = []string{
	"categories", "deleted_defaults", "accounts", "credit_card_repayment_summaries", "recurring", "transactions",
	invoicesTable, invoiceItemsTable, tagsTable, tagLinksTable,
	"exchange_rates", "exchange_rate_settings", "budgets",
	"stocks", "stock_dividends", "stock_recurring", "stock_transactions", "stock_settings", "user_settings",
	"invoice_carriers", "invoice_imports",
}

// check 核對一批資料列指向的目標，清掉或略過不屬於自己的。回傳留下的列。
func (m *merger) check(ctx context.Context, table string, rows []row) ([]row, error) {
	for _, ref := range references[table] {
		if ref.table == table {
			continue // 整張表寫完後由 clearLoose 處理
		}
		var ids []string
		for _, v := range rows {
			if ref.table == "categories" && jsin.Truthy(v[ref.column]) {
				v[ref.column] = m.categoryID(*param(v[ref.column]))
			}
			if jsin.Truthy(v[ref.column]) {
				ids = append(ids, *param(v[ref.column]))
			}
		}
		owned, others, err := m.owners(ctx, ref.table, ids)
		if err != nil {
			return nil, err
		}
		kept := rows[:0]
		for _, v := range rows {
			id := ""
			if jsin.Truthy(v[ref.column]) {
				id = *param(v[ref.column])
			}
			switch {
			case owned[id], id == "" && ref.missing != required, ref.missing == keepDeleted && !others[id]:
			case ref.missing == clearNull:
				v[ref.column] = nil
			case ref.missing == clearEmpty:
				v[ref.column] = ""
			default:
				continue
			}
			kept = append(kept, v)
		}
		rows = kept
	}
	if table == "transactions" && m.needAccount {
		for _, v := range rows {
			if v["account_id"] == nil {
				v["account_id"] = ""
			}
		}
	}
	return rows, nil
}

// owners 查出 ids 裡哪些屬於這個帳本，哪些屬於別人。兩邊都沒有的就是不存在。
func (m *merger) owners(ctx context.Context, table string, ids []string) (owned, others map[string]bool, err error) {
	owned, others = map[string]bool{}, map[string]bool{}
	if len(ids) == 0 {
		return owned, others, nil
	}
	// 表名來自上面固定的清單，不是備份檔的內容。
	rows, err := m.tx.Query(ctx, "SELECT id, user_id = $1 FROM "+table+" WHERE id = ANY($2::text[])", m.scope.OwnerID, ids)
	if err != nil {
		return nil, nil, err
	}
	var id string
	var mine bool
	_, err = pgx.ForEachRow(rows, []any{&id, &mine}, func() error {
		if mine {
			owned[id] = true
		} else {
			others[id] = true
		}
		return nil
	})
	return owned, others, err
}

// clearLoose 清掉剛寫入的資料列裡，指向同一張表、但目標不屬於自己的欄位。
//
// 例如轉帳的兩筆交易互相指著對方，寫第一筆時第二筆還不在，所以整張表寫完才能判斷。
// xmin 是寫入這一列的交易，只處理這次還原的資料，不更動原本就有的。
func (m *merger) clearLoose(ctx context.Context, table string) error {
	for _, ref := range references[table] {
		if ref.table != table {
			continue
		}
		if _, err := m.tx.Exec(ctx, fmt.Sprintf(`UPDATE %[1]s t SET %[2]s = '' WHERE t.user_id = $1 AND t.xmin = pg_current_xact_id()::xid AND t.%[2]s <> ''
			AND NOT EXISTS (SELECT 1 FROM %[1]s o WHERE o.id = t.%[2]s AND o.user_id = t.user_id)`, table, ref.column), m.scope.OwnerID); err != nil {
			return err
		}
	}
	return nil
}
