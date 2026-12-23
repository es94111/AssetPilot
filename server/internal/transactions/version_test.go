package transactions_test

import (
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

// 甲讀到版本 V 之後，乙先改了同一筆。甲再拿 V 送出修改必須得到 409，否則乙的修改會被無聲覆蓋。
// 時鐘固定在 V，代表兩次修改落在同一毫秒。
func TestVersionAlwaysAdvances(t *testing.T) {
	clock := time.UnixMilli(now)
	e := setup(t)
	e.API = testapi.New(t, e.s, func(_ *httpapi.Router, d *core.Deps) {
		d.Now = func() time.Time { return clock }
		d.Audit = audit.New(audit.Options{Store: d.Store, Env: d.Env, Now: d.Now, Log: d.Log})
	}, transactions.Register, transactions.RegisterBatch)

	const edit = `{"type":"expense","amount":%d,"date":"2026-01-01","categoryId":"lunch","accountId":"bank","note":"%s","expectedUpdatedAt":%d}`
	for _, tc := range []struct{ name, method, url, body string }{
		{"對照組：單筆修改", "PUT", "", fmt.Sprintf(edit, 99, "乙", now)},
		{"批次修改", "POST", "batch-update", `{"ids":["%s"],"patch":{"categoryId":"dinner"}}`},
		{"還原備註", "POST", "restore", fmt.Sprintf(`{"expectedUpdatedAt":%d}`, now)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			id := "tx-" + tc.method + tc.url
			e.seed(id, fmt.Sprintf("note_ai_modified = 1, pre_ai_note = '原備註', updated_at = %d", now))
			url, body := path+"/"+id, tc.body
			switch tc.url {
			case "batch-update":
				url, body = path+"/batch-update", fmt.Sprintf(tc.body, id)
			case "restore":
				url += "/restore-ai-note"
			}
			if w := e.Do("u", tc.method, url, body); w.Code != http.StatusOK {
				t.Fatalf("乙的修改失敗：%d %s", w.Code, w.Body)
			}
			state := func() string {
				return testdb.One[string](t, e.s, "SELECT 'updated_at=' || updated_at || ' category=' || category_id || ' note=' || note FROM transactions WHERE id = $1", id)
			}
			before := state()
			w := e.Do("u", "PUT", path+"/"+id, fmt.Sprintf(edit, 10, "甲", now))
			if w.Code != http.StatusConflict {
				t.Errorf("甲拿舊版本修改得到 %d，應為 409\n乙改完：%s\n甲改完：%s", w.Code, before, state())
			}
		})
	}
}

// 資料庫裡的版本比目前時間新（主機校時，或先前連續修改往前推），批次修改也不能讓版本倒退。
func TestBatchUpdateNeverGoesBack(t *testing.T) {
	e := setup(t).batch()
	future := testapi.Start.Add(time.Hour).UnixMilli()
	e.seed("a", fmt.Sprintf("updated_at = %d", future))
	if w := e.Do("u", "POST", path+"/batch-update", `{"ids":["a"],"patch":{"date":"2026-02-02"}}`); w.Code != http.StatusOK {
		t.Fatal(w.Code, w.Body)
	}
	if got := testdb.One[int64](t, e.s, "SELECT updated_at FROM transactions WHERE id = 'a'"); got <= future {
		t.Errorf("版本從 %d 倒退成 %d", future, got)
	}
}
