package userdata

import (
	"context"
	"errors"
	"fmt"
	"maps"
	"math"
	"regexp"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/tags"
)

// column 限制欄位名稱。欄位名稱來自上傳的檔案，會直接放進 SQL，只能是一般的識別字。
var column = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]*$`)

// insertSQL 只寫入備份裡有的欄位，其餘用資料表的預設值。較舊的備份會缺少後來新增的欄位。
func insertSQL(table string, v row) (string, []any, error) {
	names := slices.Sorted(maps.Keys(v))
	marks, args := make([]string, len(names)), make([]any, len(names))
	for i, name := range names {
		if !column.MatchString(name) {
			return "", nil, bundleError("備份檔含無效的欄位名稱，可能已損毀或被竄改")
		}
		marks[i], args[i] = fmt.Sprintf("$%d", i+1), param(v[name])
	}
	return "INSERT INTO " + table + " (" + strings.Join(names, ", ") + ") VALUES (" + strings.Join(marks, ", ") + ")", args, nil
}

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
		return false, errors.New("發票品項的順序不是整數")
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

func (m *merger) tagLink(ctx context.Context, v row) (bool, error) {
	if same := m.tags[jsText(v["tag_id"])]; same != "" {
		v["tag_id"] = same
	}
	return m.q.UserDataTagExists(ctx, dbq.UserDataTagExistsParams{ID: jsText(v["tag_id"]), UserID: m.scope.OwnerID})
}
