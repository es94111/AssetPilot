package smartassist

import (
	"context"
	"fmt"
	"regexp"
	"slices"
	"sort"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	bankHistoryDays    = 180
	independentMatches = 3 // 不是從銀行通知來的紀錄要有這麼多筆，才能自動套用分類
)

var (
	bankNote = regexp.MustCompile(`^([^\n\r\x{2028}\x{2029}]*?)｜信用卡末四碼 \d{4}(?:｜\d{2}:\d{2})?｜(?:中國信託消費通知|永豐銀行信用卡消費通知)$`)
	// 舊版匯入的中信通知在備註最後一行留有識別碼。
	legacyMarker = regexp.MustCompile(`(?i)(?:^|\r?\n)\[中信通知 [0-9a-f]{64}\]$`)
)

// BankItem 是一筆等待分類的銀行消費。Date 必須先用 usertime.ValidDate 檢查過。
type BankItem struct {
	Key      string
	Merchant string
	Date     string
}

// BankSuggestion 是一筆消費的分類建議。
type BankSuggestion struct {
	CategoryID   string  `json:"categoryId"`
	CategoryName string  `json:"categoryName"`
	ParentName   *string `json:"parentName"`
	MatchedCount int     `json:"matchedCount"`
}

// BankResult 和 BankItem 依 Key 對應，順序相同。
type BankResult struct {
	Key string `json:"key"`
	// AutoCategoryID 有值代表同商家的紀錄夠多而且分類一致，可以直接套用。
	AutoCategoryID *string          `json:"autoCategoryId"`
	Suggestions    []BankSuggestion `json:"suggestions"`
}

// purchase 是一筆有商家名稱的歷史支出。
type purchase struct {
	pastNote
	merchant       string
	fromBankNotice bool
}

// BankSuggestions 對應 getBankBackfillCategorySuggestions，只參考每筆消費日之前 180 天的支出。
// 不檢查開關，呼叫前先用 Enabled 確認。
func BankSuggestions(ctx context.Context, db dbq.DBTX, ownerID string, items []BankItem) ([]BankResult, error) {
	out := make([]BankResult, len(items))
	var dates []string
	for i, item := range items {
		out[i].Key = item.Key
		if normalizeMerchant(item.Merchant) != "" {
			dates = append(dates, item.Date)
		}
	}
	if len(dates) == 0 {
		return out, nil
	}
	s, err := newScorer(ctx, db, ownerID, "expense")
	if err != nil {
		return nil, err
	}
	history, err := purchases(ctx, db, ownerID, dates)
	if err != nil {
		return nil, err
	}
	for i, item := range items {
		merchant := normalizeMerchant(item.Merchant)
		if merchant == "" {
			continue
		}
		start, _ := usertime.AddDays(item.Date, -bankHistoryDays) // purchases 已經檢查過日期
		earlier := history[firstOnOrAfter(history, start):firstOnOrAfter(history, item.Date)]
		if agreed := s.consensus(merchant, earlier); agreed != nil {
			out[i].AutoCategoryID = &agreed.CategoryID
			out[i].Suggestions = []BankSuggestion{*agreed}
			continue
		}
		past := make([]pastNote, len(earlier))
		for j, p := range earlier {
			past[j] = p.pastNote
		}
		suggestions, err := s.suggest(merchant, item.Date, past)
		if err != nil {
			return nil, err
		}
		for _, c := range suggestions {
			out[i].Suggestions = append(out[i].Suggestions, BankSuggestion{c.CategoryID, c.CategoryName, c.ParentName, c.MatchedCount})
		}
	}
	return out, nil
}

// consensus 在同商家的紀錄全部是同一個分類，而且使用者自己記的夠多時，回傳那個分類。
func (s *scorer) consensus(merchant string, earlier []purchase) *BankSuggestion {
	matched, independent, agreed := 0, 0, ""
	for _, p := range earlier {
		if p.merchant != merchant {
			continue
		}
		if matched > 0 && p.categoryID != agreed {
			return nil
		}
		agreed = p.categoryID
		matched++
		if !p.fromBankNotice {
			independent++
		}
	}
	category, ok := s.categories[agreed]
	if !ok || independent < independentMatches {
		return nil
	}
	return &BankSuggestion{category.ID, category.Name, category.ParentName, matched}
}

// purchases 依日期由舊到新讀出所有消費日之前 180 天的支出，重疊的期間只讀一次。
func purchases(ctx context.Context, db dbq.DBTX, ownerID string, dates []string) ([]purchase, error) {
	periods := dbq.SmartassistExpenseNotesParams{UserID: ownerID}
	slices.Sort(dates)
	for _, date := range dates {
		start, ok := usertime.AddDays(date, -bankHistoryDays)
		if !ok {
			return nil, fmt.Errorf("消費日期無效：%q", date)
		}
		if last := len(periods.Ends) - 1; last >= 0 && start <= periods.Ends[last] {
			periods.Ends[last] = date
		} else {
			periods.Starts, periods.Ends = append(periods.Starts, start), append(periods.Ends, date)
		}
	}
	rows, err := dbq.New(db).SmartassistExpenseNotes(ctx, periods)
	if err != nil {
		return nil, err
	}
	var out []purchase
	for _, row := range rows {
		if merchant, notice := historyMerchant(deref(row.Note)); merchant != "" {
			out = append(out, purchase{pastNote{deref(row.CategoryID), row.Date, tokenize(merchant)}, merchant, notice})
		}
	}
	return out, nil
}

func firstOnOrAfter(history []purchase, date string) int {
	return sort.Search(len(history), func(i int) bool { return history[i].date >= date })
}

// normalizeMerchant 對應同名函式與 hasMerchant，沒有可用的商家名稱時回傳空字串。
func normalizeMerchant(merchant string) string {
	merchant = lower(strings.Join(strings.FieldsFunc(textx.NFKC(merchant), textx.IsSpace), " "))
	switch merchant {
	case "商店未提供", "商家未提供", "未提供":
		return ""
	}
	return merchant
}

// historyMerchant 對應 readHistoryMerchant，從備註取出商家名稱，並回答備註是不是銀行通知產生的。
func historyMerchant(note string) (merchant string, fromBankNotice bool) {
	note = textx.Trim(note)
	merchant = textx.Trim(legacyMarker.ReplaceAllLiteralString(note, ""))
	fromBankNotice = merchant != note
	if m := bankNote.FindStringSubmatch(merchant); m != nil {
		merchant, fromBankNotice = m[1], true
	}
	return normalizeMerchant(merchant), fromBankNotice
}
