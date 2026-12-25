package accounts

import (
	"context"
	"errors"
	"fmt"
	"math"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/userdefaults"
)

// Account 對應 CreatedAccount，是新增與修改後回傳的帳戶，不含即時餘額。
type Account struct {
	ID                  string   `json:"id"`
	Name                string   `json:"name"`
	Category            string   `json:"category"`
	AccountType         string   `json:"accountType"`
	InitialBalance      float64  `json:"initialBalance"`
	Currency            string   `json:"currency"`
	Icon                string   `json:"icon"`
	ExcludeFromTotal    bool     `json:"excludeFromTotal"`
	LinkedBankID        *string  `json:"linkedBankId"`
	OverseasFeeRate     *float64 `json:"overseasFeeRate"`
	StatementClosingDay *int64   `json:"statementClosingDay"`
	IsActive            bool     `json:"isActive"`
	UpdatedAt           int64    `json:"updatedAt"`
}

// apiError 是帳戶與還款計畫的錯誤內容。沒有的欄位不輸出。
type apiError struct {
	Error          string `json:"error"`
	Code           string `json:"code,omitzero"`
	Field          string `json:"field,omitzero"`
	ReferenceCount int64  `json:"referenceCount,omitzero"`
}

func invalid(field, message string) error {
	return httpapi.RejectBody(http.StatusBadRequest, apiError{Error: message, Code: "ValidationError", Field: field})
}

func missing(message string) error {
	return httpapi.RejectBody(http.StatusNotFound, apiError{Error: message, Code: "NotFound"})
}

const (
	noAccount = "資源不存在或無權限"
	noBank    = "指定的銀行帳戶不存在"
)

func lock(ctx context.Context, tx pgx.Tx, ownerID string, domains ...string) error {
	for _, domain := range domains {
		if err := store.LockOwner(ctx, tx, domain, ownerID); err != nil {
			return err
		}
	}
	return nil
}

func accountName(v string) (string, error) {
	v = textx.Trim(v)
	if n := textx.Len(v); n < 1 || n > 64 {
		return "", invalid("name", "名稱必須為 1~64 字元")
	}
	return v, nil
}

func feeRate(v any) (*float64, error) {
	rate := jsin.Number(v)
	if !(rate >= 0 && rate <= 100) {
		return nil, invalid("overseasFeeRate", "海外手續費率須為 0~100（百分比）")
	}
	return new(money.Round2(rate) + 0), nil // 加 0 讓 -0 變成 0
}

func closingDay(v any) (*int64, error) {
	if v == nil || v == "" {
		return nil, nil
	}
	day := ParseClosingDay(v)
	if day == nil {
		return nil, invalid("statementClosingDay", "結帳日須為 1~31")
	}
	return day, nil
}

// initialBalance 讀取期初餘額。台幣是整數，外幣有兩位小數。v6 的外幣也只存整數。
func initialBalance(v any, currency string) (float64, error) {
	n := jsin.Number(v)
	if math.IsNaN(n) || math.IsInf(n, 0) {
		return 0, invalid("initialBalance", "初始餘額必須為有限數值")
	}
	return roundBalance(n, currency), nil
}

// roundBalance 把金額取到帳戶幣別的位數。加 0 讓 -0 變成 0。
func roundBalance(n float64, currency string) float64 {
	if currency == "TWD" {
		return money.JSRound(n) + 0
	}
	return money.Round2(n) + 0
}

func linkedBank(ctx context.Context, q *dbq.Queries, ownerID, id string) (*string, error) {
	ok, err := q.AccountsIsBank(ctx, dbq.AccountsIsBankParams{ID: id, UserID: ownerID})
	if err != nil {
		return nil, err
	}
	if !ok {
		return nil, httpapi.Reject(http.StatusBadRequest, noBank)
	}
	return &id, nil
}

func flag(on bool) *int64 {
	if on {
		return new(int64(1))
	}
	return new(int64(0))
}

// Create 對應 createAccount，自己會取得 accounts 鎖。
// 輸入不合規則時回傳 httpapi.RejectError，內容和站內 API 相同，公開 API 可以原樣送出。
func Create(ctx context.Context, tx pgx.Tx, ownerID string, body jsin.Body, now time.Time) (Account, error) {
	if err := lock(ctx, tx, ownerID, "accounts"); err != nil {
		return Account{}, err
	}
	return insert(ctx, tx, ownerID, ids.New(), body, now)
}

type createdAccount struct {
	Account
	Inserted *bool `json:"inserted,omitempty"` // 有送 clientRef 才有，false 代表這是第一次送出時存好的那一個
}

// createOnce 用同一個 ref 再送一次時，回傳第一次存好的那個帳戶現在的內容，不檢查也不修改。
func createOnce(ctx context.Context, tx pgx.Tx, ownerID, ref string, body jsin.Body, now time.Time) (out createdAccount, err error) {
	if err := lock(ctx, tx, ownerID, "accounts"); err != nil {
		return out, err
	}
	id := ids.FromRef("account", ownerID, ref)
	row, err := dbq.New(tx).AccountsGet(ctx, dbq.AccountsGetParams{ID: id, UserID: ownerID})
	if err == nil {
		return createdAccount{fromRow(row), new(false)}, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return out, err
	}
	a, err := insert(ctx, tx, ownerID, id, body, now)
	return createdAccount{a, new(true)}, err
}

// insert 要在取得 accounts 鎖之後呼叫。
func insert(ctx context.Context, tx pgx.Tx, ownerID, id string, body jsin.Body, now time.Time) (Account, error) {
	q := dbq.New(tx)
	name, err := accountName(truthyText(body["name"]))
	if err != nil {
		return Account{}, err
	}
	a := Account{
		ID: id, Name: name, Category: CategoryOf(body["category"], truthyText(body["accountType"])),
		Currency: money.NormalizeCurrency(truthyText(body["currency"])), Icon: NormalizeIcon(truthyText(body["icon"])),
		ExcludeFromTotal: jsin.Truthy(body["excludeFromTotal"]), UpdatedAt: now.UnixMilli(),
	}
	a.AccountType = TypeFromCategory(a.Category)
	card := a.Category == CreditCard
	a.IsActive = !card || body["isActive"] != false
	if card {
		if v := body["overseasFeeRate"]; v != nil {
			if a.OverseasFeeRate, err = feeRate(v); err != nil {
				return Account{}, err
			}
		}
		if a.StatementClosingDay, err = closingDay(body["statementClosingDay"]); err != nil {
			return Account{}, err
		}
		if v := body["linkedBankId"]; jsin.Truthy(v) {
			if a.LinkedBankID, err = linkedBank(ctx, q, ownerID, text(v)); err != nil {
				return Account{}, err
			}
		}
	}
	if a.InitialBalance, err = initialBalance(body["initialBalance"], a.Currency); err != nil {
		return Account{}, err
	}
	return a, q.AccountsInsert(ctx, dbq.AccountsInsertParams{
		ID: a.ID, UserID: ownerID, Name: a.Name, Category: &a.Category, AccountType: &a.AccountType,
		InitialBalance: &a.InitialBalance, Currency: &a.Currency, Icon: &a.Icon, ExcludeFromTotal: flag(a.ExcludeFromTotal),
		LinkedBankID: a.LinkedBankID, OverseasFeeRate: a.OverseasFeeRate, StatementClosingDay: a.StatementClosingDay,
		IsActive: flag(a.IsActive), CreatedAt: new(userdefaults.Today(now)), UpdatedAt: &a.UpdatedAt,
	})
}

func find(ctx context.Context, q *dbq.Queries, ownerID, id string) (dbq.Account, error) {
	row, err := q.AccountsGet(ctx, dbq.AccountsGetParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		err = missing(noAccount)
	}
	return row, err
}

// Update 對應 updateAccount，沒送的欄位維持原值。自己會依序取得需要的鎖。
//
// 改變幣別或把證券帳戶改成其他類型時，另外鎖住交易或股票，避免檢查後才新增的交易漏掉。
func Update(ctx context.Context, tx pgx.Tx, ownerID, id string, body jsin.Body, nowMS int64) (Account, error) {
	if err := lock(ctx, tx, ownerID, "accounts"); err != nil {
		return Account{}, err
	}
	q := dbq.New(tx)
	old, err := find(ctx, q, ownerID, id)
	if err != nil {
		return Account{}, err
	}
	expected := body["expectedUpdatedAt"]
	if expected == nil {
		expected = body["expected_updated_at"]
	}
	if expected != nil {
		if err := httpapi.CheckVersion(deref(old.UpdatedAt), expected); err != nil {
			return Account{}, err
		}
	}
	next := dbq.AccountsUpdateParams{
		ID: id, UserID: ownerID, UpdatedAt: new(httpapi.NextVersion(nowMS, deref(old.UpdatedAt))),
		Icon: new(NormalizeIcon(deref(old.Icon))), ExcludeFromTotal: flag(deref(old.ExcludeFromTotal) != 0),
		InitialBalance: new(deref(old.InitialBalance)), IsActive: flag(true),
	}
	oldCurrency := money.NormalizeCurrency(deref(old.Currency))
	currency := oldCurrency
	if v, ok := body["currency"]; ok {
		currency = money.NormalizeCurrency(truthyText(v))
	}
	next.Currency = &currency
	if v, ok := body["icon"]; ok {
		next.Icon = new(NormalizeIcon(truthyText(v)))
	}
	name := old.Name
	if v, ok := body["name"]; ok {
		name = text(v)
	}
	if next.Name, err = accountName(name); err != nil {
		return Account{}, err
	}
	oldCategory := CategoryOf(deref(old.Category), deref(old.AccountType))
	category := oldCategory
	_, hasCategory := body["category"]
	_, hasType := body["accountType"]
	if hasCategory || hasType {
		category = CategoryOf(body["category"], truthyText(body["accountType"]))
	}
	next.Category, next.AccountType = &category, new(TypeFromCategory(category))
	if err := guardChange(ctx, tx, ownerID, id, currency != oldCurrency, oldCategory, category); err != nil {
		return Account{}, err
	}
	if v, ok := body["excludeFromTotal"]; ok {
		next.ExcludeFromTotal = flag(jsin.Truthy(v))
	}
	if category == CreditCard {
		if err := updateCard(ctx, q, ownerID, old, body, &next); err != nil {
			return Account{}, err
		}
	}
	if v, ok := body["initialBalance"]; ok {
		balance, err := initialBalance(v, currency)
		if err != nil {
			return Account{}, err
		}
		next.InitialBalance = &balance
	} else if currency != oldCurrency { // 外幣改成台幣時，原本的小數也要取整
		next.InitialBalance = new(roundBalance(deref(old.InitialBalance), currency))
	}
	row, err := q.AccountsUpdate(ctx, next)
	if err != nil {
		return Account{}, err
	}
	return fromRow(row), nil
}

// guardChange 檢查類型和幣別能不能改。類型的檢查在前，順序和 Node 相同。
func guardChange(ctx context.Context, tx pgx.Tx, ownerID, id string, newCurrency bool, from, to string) error {
	q := dbq.New(tx)
	if newCurrency {
		if err := lock(ctx, tx, ownerID, "transactions"); err != nil {
			return err
		}
	}
	if to != Securities {
		if from == Securities {
			if err := lock(ctx, tx, ownerID, "stocks"); err != nil {
				return err
			}
		}
		used, err := q.AccountsHasDayTrade(ctx, dbq.AccountsHasDayTradeParams{UserID: ownerID, ID: id})
		if err != nil {
			return err
		}
		if used {
			return httpapi.Reject(http.StatusBadRequest, "此帳戶仍有現股當沖交易，請先移除相關當沖標記後再變更帳戶類型")
		}
	}
	if !newCurrency {
		return nil
	}
	n, err := q.AccountsReferences(ctx, dbq.AccountsReferencesParams{ID: id, UserID: ownerID})
	if err == nil && n > 0 {
		err = httpapi.RejectBody(http.StatusUnprocessableEntity, apiError{
			Error: "此帳戶已有交易紀錄，無法變更幣別；如需不同幣別請新增帳戶", Code: "CurrencyLocked", ReferenceCount: n,
		})
	}
	return err
}

// updateCard 處理只有信用卡才有的欄位。其他帳戶一律啟用，這些欄位清空。
func updateCard(ctx context.Context, q *dbq.Queries, ownerID string, old dbq.Account, body jsin.Body, next *dbq.AccountsUpdateParams) error {
	var err error
	next.IsActive = flag(old.IsActive == nil || *old.IsActive != 0)
	if v, ok := body["isActive"]; ok {
		next.IsActive = flag(jsin.Truthy(v))
	}
	next.OverseasFeeRate = old.OverseasFeeRate
	if v, ok := body["overseasFeeRate"]; ok {
		next.OverseasFeeRate = nil
		if v != nil && v != "" {
			if next.OverseasFeeRate, err = feeRate(v); err != nil {
				return err
			}
		}
	}
	next.LinkedBankID = presence(old.LinkedBankID)
	if v, ok := body["linkedBankId"]; ok {
		next.LinkedBankID = nil
		if v != nil && v != "" {
			if next.LinkedBankID, err = linkedBank(ctx, q, ownerID, text(v)); err != nil {
				return err
			}
		}
	}
	next.StatementClosingDay = old.StatementClosingDay
	if v, ok := body["statementClosingDay"]; ok {
		next.StatementClosingDay, err = closingDay(v)
	}
	return err
}

func fromRow(row dbq.Account) Account {
	a := Account{
		ID: row.ID, Name: row.Name, Category: CategoryOf(deref(row.Category), deref(row.AccountType)),
		AccountType: deref(row.AccountType), InitialBalance: deref(row.InitialBalance),
		Currency: money.NormalizeCurrency(deref(row.Currency)), Icon: NormalizeIcon(deref(row.Icon)),
		ExcludeFromTotal: deref(row.ExcludeFromTotal) == 1, LinkedBankID: presence(row.LinkedBankID),
		OverseasFeeRate: row.OverseasFeeRate, IsActive: row.IsActive == nil || *row.IsActive != 0, UpdatedAt: deref(row.UpdatedAt),
	}
	if a.Category == CreditCard {
		a.StatementClosingDay = ClosingDay(row.StatementClosingDay)
	}
	return a
}

// Delete 對應 deleteAccount，自己會依序取得帳戶、交易與股票的鎖。
//
// 至少要保留一個帳戶，還有交易的帳戶不能刪除。expected 是用戶端看到的版本，nil 代表不檢查。
func Delete(ctx context.Context, tx pgx.Tx, ownerID, id string, expected any) error {
	if err := lock(ctx, tx, ownerID, "accounts", "transactions", "stocks"); err != nil {
		return err
	}
	q := dbq.New(tx)
	old, err := find(ctx, q, ownerID, id)
	if err != nil {
		return err
	}
	if expected != nil {
		if err := httpapi.CheckVersion(deref(old.UpdatedAt), expected); err != nil {
			return err
		}
	}
	count, err := q.AccountsCount(ctx, ownerID)
	if err != nil {
		return err
	}
	if count <= 1 {
		return httpapi.Reject(http.StatusBadRequest, "至少需保留一個帳戶")
	}
	n, err := q.AccountsReferences(ctx, dbq.AccountsReferencesParams{ID: id, UserID: ownerID})
	if err != nil {
		return err
	}
	if n > 0 {
		return httpapi.RejectBody(http.StatusUnprocessableEntity, apiError{
			Error: fmt.Sprintf("請先處理該帳戶上的 %d 筆交易（可批次移到其他帳戶或刪除）", n),
			Code:  "AccountInUse", ReferenceCount: n,
		})
	}
	used, err := q.AccountsHasDayTrade(ctx, dbq.AccountsHasDayTradeParams{UserID: ownerID, ID: id})
	if err != nil {
		return err
	}
	if used {
		return httpapi.Reject(http.StatusBadRequest, "此帳戶仍有現股當沖交易，請先移除相關當沖標記後再刪除帳戶")
	}
	if err := q.AccountsUnlinkBank(ctx, dbq.AccountsUnlinkBankParams{ID: id, UserID: ownerID}); err != nil {
		return err
	}
	return q.AccountsDelete(ctx, dbq.AccountsDeleteParams{ID: id, UserID: ownerID})
}
