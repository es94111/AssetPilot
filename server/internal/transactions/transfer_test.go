package transactions_test

import (
	"fmt"
	"math/rand/v2"
	"net/http/httptest"
	"sync"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type pair struct{ TransferOut, TransferIn struct{ ID string } }

// transfer 從 bank 轉到 cash，回傳轉出與轉入的識別碼。
func (e env) transfer(amount int) (out, in string) {
	e.t.Helper()
	p := testapi.Read[pair](e.t, e.Do("u", "POST", path+"/transfer", fmt.Sprintf(`{"fromId":"bank","toId":"cash","amount":%d,"date":"2026-01-02"}`, amount)), 201)
	return p.TransferOut.ID, p.TransferIn.ID
}

// 台幣銀行還美元信用卡時，轉出是台幣、轉入是美元。只改備註或日期時，另一筆的幣別、原幣金額與匯率都不變。
// 金額真的改變時，另一筆用自己的匯率換算，幣別仍然不變。
func TestPeerKeepsItsCurrency(t *testing.T) {
	e := setup(t).full()
	testdb.Exec(t, e.s, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, account_id, transfer_to_account_id, linked_id, note, repayment_summary_id, updated_at) VALUES
		('o', 'u', 'transfer_out', 3210, 3210, 3210, 'TWD', '1', '2026-01-02', 'bank', 'usd', 'i', '信用卡還款', 'sum', 1),
		('i', 'u', 'transfer_in', 3209.92, 3209.92, 100.31, 'USD', '32', '2026-01-02', 'usd', 'bank', 'o', '信用卡還款', 'sum', 1)`)
	check := func(step, id, date string, amount, original float64, currency string) {
		t.Helper()
		row := e.row(id)
		if row["amount"] != amount || row["twd_amount"] != amount || row["original_amount"] != original || row["currency"] != currency || row["date"] != date {
			t.Errorf("%s：%s 是 %v %v（台幣 %v），日期 %v", step, id, row["currency"], row["original_amount"], row["amount"], row["date"])
		}
	}
	e.ok("PUT", path+"/o", `{"type":"transfer_out","amount":3210,"date":"2026-01-03","accountId":"bank","note":"一月卡費"}`)
	check("只改備註與日期", "i", "2026-01-03", 3209.92, 100.31, "USD")
	e.ok("PUT", path+"/o", `{"type":"transfer_out","amount":6400,"date":"2026-01-03","accountId":"bank"}`)
	check("改轉出的台幣", "i", "2026-01-03", 6400, 200, "USD")
	e.ok("PUT", path+"/i", `{"type":"transfer_in","amount":50,"currency":"USD","fxRate":32,"date":"2026-01-03","accountId":"usd"}`)
	check("改轉入的美元", "o", "2026-01-03", 1600, 1600, "TWD")
	check("改轉入的美元", "i", "2026-01-03", 1600, 50, "USD")
}

// 全選再批次改分類時，轉帳沒有分類，要略過並列出來。只選轉帳時說明原因。
func TestBatchCategorySkipsTransfers(t *testing.T) {
	e := setup(t).full()
	e.subscribe()
	out, in := e.transfer(5)
	id := e.create(`{"type":"expense","accountId":"bank","amount":10,"date":"2026-01-02"}`).ID
	before, events := e.row(out)["updated_at"], len(e.events())
	got := testapi.Read[struct {
		AffectedIDs, SkippedIDs []string
		Updated                 int
	}](t, e.Do("u", "POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q,%q,%q],"patch":{"categoryId":"lunch"}}`, out, in, id)), 200)
	if e.row(id)["category_id"] != "lunch" || got.Updated != 1 || fmt.Sprint(got.AffectedIDs, got.SkippedIDs) != fmt.Sprint([]string{id}, []string{out, in}) {
		t.Errorf("得到 %+v，支出的分類是 %v", got, e.row(id)["category_id"])
	}
	for _, leg := range []string{out, in} {
		if c := e.row(leg)["category_id"]; c != nil && c != "" {
			t.Errorf("轉帳的分類變成 %v", c)
		}
	}
	if e.row(out)["updated_at"] != before || len(e.events()) != events+1 {
		t.Errorf("沒有改到的轉帳不該有新版本或事件：%v", e.events())
	}
	if w := e.Do("u", "POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q],"patch":{"categoryId":"lunch"}}`, out)); w.Code != 400 {
		t.Errorf("只選轉帳得到 %d %s", w.Code, w.Body)
	}

	// 同時改日期時，轉帳仍然改日期，只有分類略過。
	e.ok("POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q,%q],"patch":{"categoryId":"dinner","date":"2026-01-09"}}`, out, id))
	if e.row(out)["date"] != "2026-01-09" || e.row(in)["date"] != "2026-01-09" || e.row(out)["category_id"] != "" || e.row(id)["category_id"] != "dinner" {
		t.Errorf("轉帳 %v，支出 %v", e.row(out), e.row(id))
	}

	// 舊版寫入的分類，下次修改時清掉。
	testdb.Exec(t, e.s, "UPDATE transactions SET category_id = 'lunch' WHERE id = $1", out)
	e.ok("PUT", path+"/"+out, `{"type":"transfer_out","amount":5,"date":"2026-01-09","accountId":"bank","categoryId":"lunch"}`)
	if c := e.row(out)["category_id"]; c != nil {
		t.Errorf("轉帳的分類是 %v", c)
	}
}

// 信用卡停用以後，舊消費的備註、金額與日期仍要能改，只有新的消費不行。
func TestOldExpenseOnDisabledCard(t *testing.T) {
	e := setup(t).full()
	id := e.create(`{"type":"expense","accountId":"card","amount":10,"date":"2026-01-02"}`).ID
	other := e.create(`{"type":"income","accountId":"card","amount":10,"date":"2026-01-02"}`).ID
	testdb.Exec(t, e.s, "UPDATE accounts SET is_active = 0 WHERE id = 'card'")
	e.ok("PUT", path+"/"+id, `{"type":"expense","accountId":"card","amount":12,"date":"2026-01-02","note":"補備註"}`)
	e.ok("POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q],"patch":{"accountId":"card","date":"2026-01-03"}}`, id))
	if row := e.row(id); row["note"] != "補備註" || row["amount"] != 12.0 || row["date"] != "2026-01-03" {
		t.Errorf("得到 %v", row)
	}
	for name, body := range map[string]string{other: "收入改成支出", e.create(`{"type":"expense","accountId":"bank","amount":10,"date":"2026-01-02"}`).ID: "從別的帳戶移過來"} {
		if w := e.Do("u", "PUT", path+"/"+name, `{"type":"expense","accountId":"card","amount":10,"date":"2026-01-02"}`); w.Code != 409 {
			t.Errorf("%s得到 %d", body, w.Code)
		}
	}
}

// 轉帳一定有兩筆，兩筆都要有帳戶，否則錢會從總資產消失或憑空出現。
func TestTransfersStayWhole(t *testing.T) {
	e := setup(t).full()
	id := e.create(`{"type":"expense","accountId":"bank","amount":10,"date":"2026-01-02"}`).ID
	out, in := e.transfer(5)
	for name, w := range map[string]*httptest.ResponseRecorder{
		"新增只有一半的轉帳": e.Do("u", "POST", path, `{"type":"transfer_out","accountId":"bank","amount":10,"date":"2026-01-02"}`),
		"支出改成轉出":    e.Do("u", "PUT", path+"/"+id, `{"type":"transfer_out","accountId":"bank","amount":10,"date":"2026-01-02"}`),
		"轉帳改成支出":    e.Do("u", "PUT", path+"/"+out, `{"type":"expense","accountId":"bank","amount":10,"date":"2026-01-02"}`),
		"清空一邊的帳戶":   e.Do("u", "PUT", path+"/"+out, `{"type":"transfer_out","amount":5,"date":"2026-01-02"}`),
		"批次清空帳戶":    e.Do("u", "POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q,%q],"patch":{"accountId":null}}`, id, in)),
	} {
		if w.Code != 400 && w.Code != 422 {
			t.Errorf("%s得到 %d %s", name, w.Code, w.Body)
		}
	}
	if e.row(id)["type"] != "expense" || e.row(id)["account_id"] != "bank" || e.row(out)["account_id"] != "bank" || e.row(in)["account_id"] != "cash" || e.count("true") != 3 {
		t.Error("被拒絕的操作改到資料")
	}
	// 舊資料可能本來就沒有帳戶，仍然可以改備註。
	testdb.Exec(t, e.s, "UPDATE transactions SET account_id = NULL WHERE id = $1", out)
	e.ok("PUT", path+"/"+out, `{"type":"transfer_out","amount":5,"date":"2026-01-02","note":"舊的"}`)
}

// 20 個請求同時改同一筆轉帳的兩邊、批次改日期與刪除。不能有 500，兩筆永遠相同。
func TestBothSidesTogether(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers+3)
	e := prepare(t, s).full()
	testdb.Warm(t, s, testdb.Workers+3)
	r := rand.New(rand.NewPCG(61, 61))
	var mu sync.Mutex
	codes := map[int]int{}
	for round := range 15 {
		out, in := e.transfer(500)
		last := round%3 == 0
		salt := r.IntN(100)
		testdb.Together(testdb.Workers, func(i int) {
			n := i + salt
			id, kind, account := out, "transfer_out", []string{"bank", "cash", "off"}[n%3]
			if i%2 == 1 {
				id, kind = in, "transfer_in"
			}
			method, url, body := "PUT", path+"/"+id, fmt.Sprintf(`{"type":%q,"amount":%d,"date":"2026-01-%02d","accountId":%q}`, kind, 100+n, 1+n%28, account)
			if i%5 == 0 {
				method, url, body = "POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q,%q],"patch":{"date":"2026-02-%02d"}}`, in, out, 1+n%28)
			}
			if last && i == 7 {
				method, url, body = "DELETE", path+"/"+id, ""
			}
			w := httptest.NewRecorder()
			e.ServeHTTP(w, e.Request("u", method, url, body))
			mu.Lock()
			codes[w.Code]++
			mu.Unlock()
			if w.Code >= 500 {
				t.Errorf("%s %s 得到 %d %s", method, body, w.Code, w.Body)
			}
		})
		if n := e.count("id IN ($1, $2)", out, in); n != 0 && n != 2 {
			t.Errorf("第 %d 輪只剩 %d 筆", round, n)
		}
	}
	bad := testdb.One[int](t, s, `SELECT count(*) FROM transactions a JOIN transactions b ON b.id = a.linked_id WHERE a.type = 'transfer_out'
		AND ((a.date, a.amount, a.original_amount, a.account_id, a.transfer_to_account_id) IS DISTINCT FROM (b.date, b.amount, b.original_amount, b.transfer_to_account_id, b.account_id) OR a.account_id = b.account_id)`)
	if bad != 0 {
		t.Errorf("%d 組轉帳兩邊不同", bad)
	}
	if codes[200] == 0 {
		t.Error("沒有任何修改成功")
	}
	t.Log(codes)
}
