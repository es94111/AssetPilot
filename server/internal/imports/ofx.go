package imports

import (
	"cmp"
	"errors"
	"fmt"
	"math"
	"slices"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const MaxOFXTransactions = 20000

type OFXResult struct {
	Version      int              `json:"version"`
	Kinds        []string         `json:"kinds"`
	Accounts     []string         `json:"accounts"`
	Currency     string           `json:"currency"`
	PeriodStart  string           `json:"periodStart"`
	PeriodEnd    string           `json:"periodEnd"`
	DateFrom     string           `json:"dateFrom"`
	DateTo       string           `json:"dateTo"`
	Transactions []OFXTransaction `json:"transactions"`
	SkippedTypes map[string]int   `json:"skippedTypes"`
	SkippedOrder []string         `json:"-"` // SkippedTypes 的名稱依出現順序，存進資料庫的文字要和 Node 相同
}

type OFXTransaction struct {
	FitID       string  `json:"fitid"`
	Date        string  `json:"date"`
	PostedDate  string  `json:"postedDate"`
	Amount      float64 `json:"amount"`
	Direction   string  `json:"direction"`
	Description string  `json:"description"`
	TypeCode    string  `json:"typeCode"`
	SecurityID  string  `json:"securityId"`
	Units       float64 `json:"units"`
}

func ofxDate(s string) string {
	// 保留帳單當地的年月日，忽略時間、毫秒與時區後綴。
	if len(s) < 8 {
		return ""
	}
	return csvDate(s[:8], "YYYYMMDD")
}

// OFX 接受零元，不接受 CSV 會計括號格式。
func ofxAmount(s string) float64 {
	s = numericText(s, true)
	if csvNumber.MatchString(s) {
		if v, err := strconv.ParseFloat(s, 64); err == nil {
			return v
		}
	}
	return math.NaN()
}

func ofxDescription(name, memo string) string {
	var parts []string
	for _, s := range []string{name, memo} {
		if text := strings.Join(strings.FieldsFunc(s, jsin.IsSpace), " "); text != "" {
			parts = append(parts, text)
		}
	}
	return textx.Slice(strings.Join(parts, " — "), 500)
}

func (r *OFXResult) appendTransaction(field func(string) string, card bool, amount float64, tx OFXTransaction) error {
	if math.IsNaN(amount) {
		amount = ofxAmount(field("TRNAMT"))
	}
	if math.IsNaN(amount) {
		return nil
	}
	date := cmp.Or(ofxDate(field("DTPOSTED")), ofxDate(field("DTTRADE")))
	if date == "" {
		return nil
	}
	if len(r.Transactions) >= MaxOFXTransactions {
		return fmt.Errorf("單次最多匯入 %d 筆，請分批上傳", MaxOFXTransactions)
	}
	tx.FitID = textx.Slice(field("FITID"), 128)
	tx.Date, tx.PostedDate = date, date
	tx.Amount = math.Abs(amount)
	tx.Direction = "credit"
	// 信用卡正值是消費，負值是退款。銀行與券商則依現金流方向。
	if (amount < 0) != card {
		tx.Direction = "debit"
	}
	tx.Description = cmp.Or(ofxDescription(field("NAME"), field("MEMO")), field("TRNTYPE"), tx.TypeCode)
	tx.TypeCode = textx.Slice(tx.TypeCode, 32)
	r.Transactions = append(r.Transactions, tx)
	if r.DateFrom == "" || date < r.DateFrom {
		r.DateFrom = date
	}
	r.DateTo = max(r.DateTo, date)
	return nil
}

func (r *OFXResult) cash(trn *ofxNode, card bool) error {
	return r.appendTransaction(trn.field, card, math.NaN(), OFXTransaction{TypeCode: trn.field("TRNTYPE")})
}

func (r *OFXResult) investment(node *ofxNode) error {
	switch node.name {
	case "INVBANKTRAN":
		if trn := node.child("STMTTRN"); trn != nil {
			return r.cash(trn, false)
		}
		return nil
	case "TRANSFER", "MARGININTEREST", "CLOSUREOPT":
		if r.SkippedTypes[node.name]++; r.SkippedTypes[node.name] == 1 {
			r.SkippedOrder = append(r.SkippedOrder, node.name)
		}
		return nil
	case "BUYSTOCK", "SELLSTOCK", "BUYMF", "SELLMF", "BUYDEBT", "SELLDEBT",
		"BUYOPT", "SELLOPT", "BUYOTHER", "SELLOTHER", "INCOME", "INVEXPENSE":
		// 只處理有收支語意的投資交易。
	default:
		return nil
	}
	// TOTAL 已帶正負號。缺少時才依買賣方向解讀 TRNAMT。
	amount := ofxAmount(node.deepField("TOTAL"))
	if math.IsNaN(amount) {
		amount = math.Abs(ofxAmount(node.deepField("TRNAMT")))
		if !strings.HasPrefix(node.name, "SELL") && node.name != "INCOME" {
			amount = -amount
		}
	}
	units := jsin.Number(node.deepField("UNITS"))
	if math.IsNaN(units) {
		units = 0
	}
	security := cmp.Or(node.deepField("UNIQUEID"), node.deepField("TICKER"))
	// INVTRAN 可能在 INVBUY 或 INVSELL 內。只有直接子節點才縮小搜尋範圍。
	trn := cmp.Or(node.child("INVTRAN"), node)
	return r.appendTransaction(trn.deepField, false, amount, OFXTransaction{
		TypeCode: node.name, SecurityID: textx.Slice(security, 64), Units: units,
	})
}

func (r *OFXResult) statement(stmt *ofxNode, accounts map[string]bool) error {
	acct := stmt.child("BANKACCTFROM", "CCACCTFROM", "INVACCTFROM")
	kind := "bank"
	switch {
	case stmt.name == "INVSTMTRS" || acct != nil && acct.name == "INVACCTFROM":
		kind = "investment"
	case stmt.name == "CCSTMTRS" || acct != nil && acct.name == "CCACCTFROM":
		kind = "credit_card"
	}
	if !slices.Contains(r.Kinds, kind) {
		r.Kinds = append(r.Kinds, kind)
	}
	if id := textx.Slice(acct.field("ACCTID"), 64); id != "" && !accounts[id] {
		accounts[id] = true
		r.Accounts = append(r.Accounts, id)
	}
	r.Currency = cmp.Or(r.Currency, stmt.field("CURDEF"))
	if bank := stmt.child("BANKTRANLIST"); bank != nil {
		if from := ofxDate(bank.field("DTSTART")); from != "" && (r.PeriodStart == "" || from < r.PeriodStart) {
			r.PeriodStart = from
		}
		r.PeriodEnd = max(r.PeriodEnd, ofxDate(bank.field("DTEND")))
		for trn := range bank.descendants("STMTTRN") {
			if err := r.cash(trn, kind == "credit_card"); err != nil {
				return err
			}
		}
	}
	if inv := stmt.child("INVTRANLIST"); inv != nil {
		for _, node := range inv.children {
			if err := r.investment(node); err != nil {
				return err
			}
		}
	}
	return nil
}

// ParseOFX 解析已解碼的 1.x SGML 或 2.x XML。呼叫端先限制檔案大小。
// 無效的金額與日期逐筆略過，超出有效交易上限則整份拒絕。
func ParseOFX(content string) (OFXResult, error) {
	text := strings.TrimPrefix(content, "\ufeff")
	if jsin.Trim(text) == "" {
		return OFXResult{}, errors.New("OFX 檔案為空")
	}
	xml := ofxXML.MatchString(text)
	root, err := parseOFXTree(text, xml)
	if err != nil {
		return OFXResult{}, err
	}
	var ofx *ofxNode
	for n := range root.descendants("OFX") {
		ofx = n
		break
	}
	if ofx == nil {
		return OFXResult{}, errors.New("無法辨識 OFX 檔頭，請確認檔案為 OFX 1.x 或 2.x 格式")
	}
	result := OFXResult{Version: 1, SkippedTypes: make(map[string]int)}
	if xml {
		result.Version = 2
	}
	accounts := make(map[string]bool)
	// Node 先依帳戶類型分組，再保留組內文件順序。
	for _, name := range []string{"STMTRS", "CCSTMTRS", "INVSTMTRS"} {
		for stmt := range ofx.descendants(name) {
			if err := result.statement(stmt, accounts); err != nil {
				return OFXResult{}, err
			}
		}
	}
	if len(result.Kinds) == 0 {
		return OFXResult{}, errors.New("OFX 檔案中找不到帳戶對帳聲明（STMTRS／CCSTMTRS／INVSTMTRS）")
	}
	return result, nil
}
