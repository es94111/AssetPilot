package routes_test

import (
	"fmt"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/ledger"
)

// goneCases 補上 isoCases 沒有的寫入：內容沒有識別碼，不會有跨帳號的問題，但一樣會寫進帳本。
var goneCases = map[string]isoCase{
	"POST /api/tags":                          {body: `{"name":"新標籤"}`},
	"POST /api/v1/tags":                       {body: `{"name":"新標籤"}`},
	"POST /api/stocks":                        {body: `{"symbol":"2330","name":"台積電","market":"TW"}`},
	"POST /api/categories/restore-defaults":   {body: `{}`},
	"POST /api/recurring/process":             {body: `{}`},
	"POST /api/recurring/suggestions/dismiss": {body: `{"signature":"新的簽章"}`},
	"POST /api/stock-recurring/process":       {body: `{}`},
	"POST /api/stock-dividends/sync":          {body: `{}`},
	"PUT /api/stock-settings":                 {body: `{"feeRate":0.001,"feeDiscount":1,"feeMinLot":20,"feeMinOdd":1,"sellTaxRateStock":0.003,"sellTaxRateEtf":0.001,"sellTaxRateWarrant":0.001,"sellTaxMin":1}`},
	"PUT /api/exchange-rates":                 {body: `{"rates":[{"currency":"JPY","rateToTwd":0.2}]}`},
	"PUT /api/exchange-rates/{currency}":      {path: []string{"JPY"}, body: `{"rateToTwd":0.2}`},
	"DELETE /api/exchange-rates/{currency}":   {path: []string{"USD"}},
	"POST /api/reconciliation/profiles":       {body: `{"name":"新格式","profile":{"columns":{"date":"日期","amount":"金額"}}}`},
	"POST /api/accounts/import":               {body: `{"rows":[{"name":"新帳戶","initialBalance":1}]}`},
	"POST /api/categories/import":             {body: `{"rows":[{"name":"新分類","type":"支出"}]}`},
	"POST /api/transactions/import":           {body: `{"autoCreate":true,"rows":[{"date":"2026-12-20","type":"支出","amount":10,"category":"新分類","account":"新帳戶","tags":"新標籤"}]}`},
	"POST /api/stock-transactions/import":     {body: `{"rows":[{"date":"2026-12-20","symbol":"2330","name":"台積電","type":"買進","shares":1000,"price":10}]}`},
	"POST /api/stock-dividends/import":        {body: `{"rows":[{"date":"2026-12-20","symbol":"2330","cashDividend":100}]}`},
}

// goneSkip 是不會寫進共用帳本的操作。
var goneSkip = map[string]string{
	"POST /api/ledgers":                              "建立新的帳本",
	"POST /api/ledgers/invitations/accept":           "見 TestAcceptWhileDeleting",
	"POST /api/ledgers/invitations/preview":          "只讀取邀請的狀態",
	"PUT /api/exchange-rates/settings":               "共用帳本不支援",
	"POST /api/exchange-rates/refresh":               "要連外網，寫入和 PUT /api/exchange-rates 相同",
	"POST /api/v1/webhooks":                          "Webhook 屬於使用者",
	"POST /api/v1/transactions/category-suggestions": "只回答建議，不寫入",
	"PUT /api/invoices/settings":                     "發票只能在個人帳本",
	"DELETE /api/invoices/settings":                  "發票只能在個人帳本",
	"POST /api/invoices/sync":                        "發票只能在個人帳本",
	"PUT /api/v1/invoices/settings":                  "發票只能在個人帳本",
	"DELETE /api/v1/invoices/settings":               "發票只能在個人帳本",
	"POST /api/v1/invoices/sync":                     "發票只能在個人帳本",
}

func goneCase(op string) (isoCase, bool) {
	if c, ok := goneCases[webEquivalent(op)]; ok {
		return c, true
	}
	c, _, ok := isoFind(op)
	return c, ok
}

// goneOperations 是所有可能寫進共用帳本的操作。讀取也算，有些會順便產生固定收支或補上預設值。
func goneOperations(t *testing.T) (out []string) {
	t.Helper()
	for _, op := range isoOperations(t) {
		method, path, _ := strings.Cut(op, " ")
		if method == "OPTIONS" || goneSkip[webEquivalent(op)] != "" ||
			!strings.HasPrefix(path, "/api/v1/") && !strings.HasPrefix(path, "/api/ledgers") && !strings.HasPrefix(path, "/api/user/report-schedules") &&
				!(*ledger.Service)(nil).IsDataPath(path) {
			continue
		}
		_, known := goneCase(op)
		if !known && method != "GET" {
			t.Errorf("%s 可能寫進共用帳本，請在 goneCases 補上測試內容，或在 goneSkip 說明原因", op)
		}
		if known || !strings.Contains(path, "{") {
			out = append(out, op)
		}
	}
	return out
}

// 刪除做完還沒提交時送出每一種操作：它們讀得到舊的資料，也通過了權限檢查。
// 提交之後不能留下任何一列，也不能是伺服器錯誤。
func TestLedgerGoneDuringEveryOperation(t *testing.T) {
	t.Parallel()
	const shards = 8
	ops := goneOperations(t)
	for shard := range shards {
		t.Run(fmt.Sprint(shard), func(t *testing.T) {
			t.Parallel()
			v := goneNew(t)
			for i := shard; i < len(ops); i += shards {
				v.gone(ops[i])
			}
		})
	}
	t.Logf("共 %d 個操作", len(ops))
}

func (v *goneSite) gone(op string) {
	v.t.Helper()
	c, _ := goneCase(op)
	send := func(owner string) *httptest.ResponseRecorder {
		target, body := c.fill(op, func(int) string { return owner })
		if strings.Contains(op, " /api/v1/") {
			target = isoWith(target, "ledgerId="+isoLedger(owner))
		}
		return v.send("yi", op, target, body, "X-Ledger-Id", isoLedger(owner))
	}
	// 對照組：帳本還在時要成功，才證明內容真的走得到寫入。isoCases 的由 TestIsolationControl 核對。
	if _, own := goneCases[webEquivalent(op)]; own {
		if w := send(v.ledger()); w.Code >= 400 {
			v.t.Errorf("對照組沒有成功：%s 得到 %d %s", op, w.Code, w.Body)
		}
	}
	owner := v.ledger()
	var w *httptest.ResponseRecorder
	deleted := v.during(owner, func() { w = send(owner) })
	if deleted.Code != 200 {
		v.t.Errorf("%s 進行時刪除帳本，得到 %d %s", op, deleted.Code, deleted.Body)
	}
	if w.Code >= 500 && w.Code != 503 { // 要連外網的，在測試裡一律是 503
		v.t.Errorf("%s 得到 %d %s", op, w.Code, w.Body)
	}
	for _, line := range v.leftovers(owner) {
		v.t.Errorf("%s（%d）留下 %s", op, w.Code, line)
	}
}
