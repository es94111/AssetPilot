package userdata

import (
	"cmp"
	"context"
	"errors"
	"math"
	"regexp"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
)

// 發票的小計與折扣是字串，格式不對時改成預設值。
var decimalText = regexp.MustCompile(`^\d{1,24}(\.\d{1,16})?$`)

func isDecimalText(v any) bool {
	s, ok := v.(string)
	return ok && decimalText.MatchString(s)
}

// invoice 整理一張發票，回傳 false 代表略過。
func (m *merger) invoice(ctx context.Context, v row) (bool, error) {
	if !isDecimalText(v["details_discount_total"]) {
		v["details_discount_total"] = "0"
	}
	if m.scope.Shared {
		return false, nil
	}
	duplicate, err := m.q.UserDataInvoiceDuplicate(ctx, dbq.UserDataInvoiceDuplicateParams{
		UserID: m.scope.OwnerID, InvoiceNumber: jsText(v["invoice_number"]), IssueDate: jsText(v["issue_date"]),
	})
	if err != nil || duplicate || !jsin.Truthy(v["transaction_id"]) {
		return !duplicate, err
	}
	_, err = m.q.UserDataLinkableExpense(ctx, dbq.UserDataLinkableExpenseParams{UserID: m.scope.OwnerID, ID: jsText(v["transaction_id"])})
	if errors.Is(err, pgx.ErrNoRows) {
		// 原本的支出不在或已經對應別的發票。解除綁定，也不要自動配對到別筆。
		v["transaction_id"], v["bound_amount"], v["auto_match_blocked"] = nil, nil, true
		return true, nil
	}
	return true, err
}

// invoiceItem 整理一個發票品項。發票被略過時，它的品項也略過。
func (m *merger) invoiceItem(ctx context.Context, v row) (bool, error) {
	position := jsin.Number(v["position"])
	if position != math.Trunc(position) || math.Abs(position) >= 1<<53 {
		return false, bundleError("發票品項的順序不是整數，沒有還原任何資料")
	}
	if m.scope.Shared {
		return false, nil
	}
	invoiceID := jsText(v["invoice_id"])
	found, err := m.q.UserDataInvoiceExists(ctx, dbq.UserDataInvoiceExistsParams{UserID: m.scope.OwnerID, ID: invoiceID})
	if err != nil || !found {
		return false, err
	}
	taken, err := m.q.UserDataInvoicePositionTaken(ctx, dbq.UserDataInvoicePositionTakenParams{InvoiceID: invoiceID, Position: int64(position)})
	if err != nil || taken {
		return false, err
	}
	if jsin.Truthy(v["category_id"]) {
		v["category_id"] = m.categoryID(jsText(v["category_id"]))
		found, err := m.q.UserDataExpenseCategoryExists(ctx, dbq.UserDataExpenseCategoryExistsParams{UserID: m.scope.OwnerID, ID: jsText(v["category_id"])})
		if err != nil {
			return false, err
		}
		if !found {
			v["category_id"] = nil
		}
	}
	for _, name := range []string{"subtotal", "adjusted_subtotal"} {
		if !isDecimalText(v[name]) {
			v[name] = ""
		}
	}
	return true, nil
}

// sameCategories 找出備份裡和目前同名、識別碼卻不同的分類。新帳號與新的共用帳本一開始就有預設分類，
// 照樣寫入會變成兩個「餐飲」。收支類型、上層與名稱都相同才沿用目前的那一個。
func (m *merger) sameCategories(ctx context.Context, files bundleReader) error {
	type place struct{ kind, parent, name string }
	rows, err := m.q.UserDataCategories(ctx, m.scope.OwnerID)
	if err != nil || len(rows) == 0 {
		return err
	}
	current, known := map[place]string{}, map[string]bool{}
	for _, c := range rows {
		known[c.ID] = true
		if at := (place{c.Type, c.ParentID, jsin.Trim(c.Name)}); current[at] == "" {
			current[at] = c.ID
		}
	}
	var parents, children []row
	if _, err := files.each("categories", map[string]bool{"id": true, "type": true, "name": true, "parent_id": true}, func(v row) error {
		if jsin.Truthy(v["parent_id"]) {
			children = append(children, v)
		} else {
			parents = append(parents, v)
		}
		return nil
	}); err != nil {
		return err
	}
	for _, v := range append(parents, children...) { // 先認出父分類，子分類才知道要找哪一個底下
		id, parent := jsText(v["id"]), m.categoryID(jsText(v["parent_id"]))
		if same := current[place{jsText(v["type"]), parent, jsin.Trim(jsText(v["name"]))}]; same != "" && !known[id] {
			m.categories[id] = same
		}
	}
	return nil
}

// categoryID 把被取代的分類換成目前同名的那一個。
func (m *merger) categoryID(id string) string { return cmp.Or(m.categories[id], id) }

// category 略過已經有同名的分類。它底下還沒有的子分類照樣補上，掛到目前的父分類。
func (m *merger) category(_ context.Context, v row) (bool, error) {
	if m.categories[jsText(v["id"])] != "" {
		return false, nil
	}
	if jsin.Truthy(v["parent_id"]) {
		v["parent_id"] = m.categoryID(jsText(v["parent_id"]))
	}
	return true, nil
}

// tag 遇到同名但識別碼不同的標籤時，沿用目前的標籤，並記下對照。
func (m *merger) tag(ctx context.Context, v row) (bool, error) {
	if !jsin.Truthy(v["name_key"]) {
		name, _ := v["name"].(string)
		v["name_key"] = tags.NameKey(name)
	}
	same, err := m.q.UserDataTagByNameKey(ctx, dbq.UserDataTagByNameKeyParams{UserID: m.scope.OwnerID, NameKey: jsText(v["name_key"])})
	if errors.Is(err, pgx.ErrNoRows) {
		return true, nil
	}
	if id := jsText(v["id"]); err == nil && same != id {
		m.tags[id] = same
		return false, nil
	}
	return true, err
}

// tagLink 把被取代的標籤換成目前同名的那一個。標籤與交易是不是自己的，由 references 核對。
func (m *merger) tagLink(_ context.Context, v row) (bool, error) {
	if same := m.tags[jsText(v["tag_id"])]; same != "" {
		v["tag_id"] = same
	}
	return true, nil
}

// settings 帶回新首頁的版面。新帳號一開始就有設定，整列會被略過，版面因此要另外處理。
// 版面是個人的，還原到共用帳本時不處理。
func (m *merger) settings(ctx context.Context, v row) (bool, error) {
	layout, ok := v["dashboard_layout"].(string)
	if !ok || m.scope.Shared {
		return true, nil
	}
	return true, usersettings.RestoreHome(ctx, m.tx, m.scope.OwnerID, layout)
}
