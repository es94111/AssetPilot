package transactions_test

import (
	"fmt"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/export"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

// full 登記交易、批次、帳戶、匯出。
func (e env) full() env {
	e.t.Helper()
	e.API = testapi.New(e.t, e.s, func(_ *httpapi.Router, d *core.Deps) {
		d.Audit = audit.New(audit.Options{Store: d.Store, Env: d.Env, Now: d.Now, Log: d.Log})
	}, transactions.Register, transactions.RegisterBatch, accounts.Register, attachments.Register, export.RegisterTransactions)
	return e
}

func (e env) ok(method, url, body string) string {
	e.t.Helper()
	w := e.Do("u", method, url, body)
	if w.Code >= 300 {
		e.t.Fatalf("%s %s %s：%d %s", method, url, body, w.Code, w.Body)
	}
	return w.Body.String()
}

// 網頁的清單可以只勾選手續費那一列再批次改日期或分類。單筆修改會用 FxFeeImmutable 拒絕，
// 批次也要拒絕，否則手續費會和原交易分開。原交易一起選取時照常修改。
func TestBatchCannotSplitFee(t *testing.T) {
	e := setup(t).full()
	c := e.create(`{"type":"expense","accountId":"card","currency":"USD","amount":100,"fxRate":32,"date":"2026-01-31","categoryId":"lunch"}`)
	if w := e.Do("u", "POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q],"patch":{"date":"2026-02-01","categoryId":"dinner"}}`, *c.FeeID)); w.Code != 422 || !strings.Contains(w.Body.String(), "FxFeeImmutable") {
		t.Errorf("只選手續費得到 %d %s", w.Code, w.Body)
	}
	e.ok("POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q,%q],"patch":{"date":"2026-02-02","categoryId":"dinner"}}`, *c.FeeID, c.ID))
	main, fee := e.row(c.ID), e.row(*c.FeeID)
	if main["date"] != "2026-02-02" {
		t.Errorf("一起選取時應該照常修改：%v", main["date"])
	}
	for _, k := range []string{"date", "category_id", "account_id"} {
		if main[k] != fee[k] {
			t.Errorf("%s：原交易是 %v，手續費是 %v", k, main[k], fee[k])
		}
	}
}

// 刪除手續費會連原交易一起刪除，Webhook 卻只通知手續費。接收端不知道原交易已經不在。
func TestDeletingFeeReportsMain(t *testing.T) {
	for _, way := range []string{"單筆", "批次"} {
		t.Run(way, func(t *testing.T) {
			e := setup(t).full()
			e.subscribe()
			c := e.create(`{"type":"expense","accountId":"card","currency":"USD","amount":100,"fxRate":32,"date":"2026-01-31"}`)
			if way == "單筆" {
				e.ok("DELETE", path+"/"+*c.FeeID, "")
			} else {
				e.ok("POST", path+"/batch-delete", fmt.Sprintf(`{"ids":[%q]}`, *c.FeeID))
			}
			if e.count("id = $1", c.ID) != 0 {
				t.Skip("原交易沒有一起刪除")
			}
			if !slices.ContainsFunc(e.events(), func(s string) bool {
				return strings.HasPrefix(s, "transaction.deleted") && strings.Contains(s, c.ID)
			}) {
				t.Errorf("原交易 %s 已經刪除，但沒有事件：%v", c.ID, e.events())
			}
		})
	}
}

// 修改轉帳其中一筆的帳戶之後，另一筆的 transfer_to_account_id 要跟著改，
// 否則匯出檔的「轉入帳戶」是舊的，而且原本的帳戶沒有交易了也不能刪除。
func TestTransferPeerAccount(t *testing.T) {
	for _, way := range []string{"批次", "單筆"} {
		t.Run(way, func(t *testing.T) {
			e := setup(t).full()
			p := testapi.Read[struct {
				TransferOut struct{ ID string }
				TransferIn  struct{ ID string }
			}](t, e.Do("u", "POST", path+"/transfer", `{"fromId":"bank","toId":"cash","amount":5,"date":"2026-01-02"}`), 201)
			out, in := p.TransferOut.ID, p.TransferIn.ID
			testdb.Exec(t, e.s, "INSERT INTO accounts (id, user_id, name, category, account_type, currency) VALUES ('bank2', 'u', 'bank2', 'bank', '銀行', 'TWD')")
			if way == "批次" {
				e.ok("POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q],"patch":{"accountId":"bank2"}}`, out))
			} else {
				e.ok("PUT", path+"/"+out, `{"type":"transfer_out","amount":5,"date":"2026-01-02","accountId":"bank2"}`)
			}
			if got := e.row(in)["transfer_to_account_id"]; got != "bank2" {
				t.Errorf("轉入那一筆記的對方帳戶是 %v，應為 bank2\n%s", got, e.ok("GET", path+"/export", ""))
			}
			if w := e.Do("u", "DELETE", "/api/accounts/bank", ""); w.Code != 200 {
				t.Errorf("bank 已經沒有交易，刪除卻得到 %d %s", w.Code, w.Body)
			}
		})
	}
}

// 轉帳兩筆的金額要相同。只改其中一筆會讓總資產憑空增加或減少。
func TestTransferAmountsStayEqual(t *testing.T) {
	e := setup(t).full()
	p := testapi.Read[struct {
		TransferOut struct{ ID string }
		TransferIn  struct{ ID string }
	}](t, e.Do("u", "POST", path+"/transfer", `{"fromId":"bank","toId":"cash","amount":500,"date":"2026-01-02"}`), 201)
	e.Do("u", "PUT", path+"/"+p.TransferOut.ID, `{"type":"transfer_out","amount":300,"date":"2026-01-02","accountId":"bank"}`)
	if a, b := e.row(p.TransferOut.ID)["amount"], e.row(p.TransferIn.ID)["amount"]; a != b {
		t.Errorf("轉出 %v 元，轉入 %v 元", a, b)
	}
}

// 轉帳兩筆的日期要相同，否則中間那幾天的餘額是錯的，匯出後也不能再配對。
func TestBatchTransferDates(t *testing.T) {
	e := setup(t).full()
	p := testapi.Read[struct {
		TransferOut struct{ ID string }
		TransferIn  struct{ ID string }
	}](t, e.Do("u", "POST", path+"/transfer", `{"fromId":"bank","toId":"cash","amount":500,"date":"2026-01-02"}`), 201)
	e.Do("u", "POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q],"patch":{"date":"2026-02-02"}}`, p.TransferOut.ID))
	if a, b := e.row(p.TransferOut.ID)["date"], e.row(p.TransferIn.ID)["date"]; a != b {
		t.Errorf("轉出在 %v，轉入在 %v", a, b)
	}
}

// 單筆修改不能把支出移到已停用的信用卡（409 CreditCardDisabled），批次也不行。
func TestBatchDisabledCard(t *testing.T) {
	e := setup(t).full()
	id := e.create(`{"type":"expense","accountId":"bank","amount":10,"date":"2026-01-02"}`).ID
	if w := e.Do("u", "PUT", path+"/"+id, `{"type":"expense","accountId":"off","amount":10,"date":"2026-01-02"}`); w.Code != 409 {
		t.Fatalf("單筆得到 %d", w.Code)
	}
	if w := e.Do("u", "POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q],"patch":{"accountId":"off"}}`, id)); w.Code != 409 {
		t.Errorf("批次得到 %d %s，帳戶是 %v", w.Code, w.Body, e.row(id)["account_id"])
	}
}

// 手續費那一筆可以附加照片。原交易改成沒有手續費時，手續費會刪除，照片要一起刪。
func TestRemovedFeeLeavesNoAttachment(t *testing.T) {
	e := setup(t).full()
	c := e.create(`{"type":"expense","accountId":"card","currency":"USD","amount":100,"fxRate":32,"date":"2026-01-31"}`)
	if w := e.Do("u", "GET", path+"/"+*c.FeeID+"/attachments", ""); w.Code != 200 { // 上傳用同一個檢查
		t.Skipf("手續費不能附加照片：%d", w.Code)
	}
	testdb.Exec(t, e.s, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, filename, mime_type, byte_size, created_at)
		VALUES ('photo', 'u', $1, 'local', 'a.png', 'image/png', 1, 1)`, *c.FeeID)
	e.put(c.ID, `{"type":"expense","accountId":"card","amount":100,"date":"2026-01-31"}`)
	if e.count("id = $1", *c.FeeID) != 0 {
		t.Fatal("手續費沒有刪除")
	}
	if n := testdb.One[int](t, e.s, "SELECT count(*) FROM transaction_attachments a WHERE NOT EXISTS (SELECT 1 FROM transactions t WHERE t.id = a.transaction_id)"); n != 0 {
		t.Errorf("留下 %d 張沒有交易的照片", n)
	}
}
