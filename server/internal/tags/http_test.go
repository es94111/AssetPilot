package tags_test

import (
	"fmt"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func setup(t *testing.T) (*store.Store, *testapi.API) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	return s, testapi.New(t, s, tags.Register)
}

func seedTag(t *testing.T, s *store.Store, owner, id string, active int) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO transaction_tags (id, user_id, name, name_key, color, is_active, created_at, updated_at)
		VALUES ($1, $2, $1, $1, '#112233', $3, 1, 1)`, id, owner, active)
}

func seedTransaction(t *testing.T, s *store.Store, id, kind string, amount float64, date string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, twd_amount, date, category_id)
		VALUES ($1, 'u', $2, $3, 'TWD', $3, $4, 'c1')`, id, kind, amount, date)
}

func link(t *testing.T, s *store.Store, transaction string, ids ...string) {
	t.Helper()
	for _, id := range ids {
		testdb.Exec(t, s, `INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) VALUES ($1, $2, 'u', 1)`, transaction, id)
	}
}

func TestReadAndWrite(t *testing.T) {
	s, a := setup(t)
	travel := testapi.Read[tags.Tag](t, a.Do("u", "POST", "/api/tags", `{"name":"  旅遊　 2026 ","color":""}`), 201)
	if travel != (tags.Tag{ID: travel.ID, Name: "旅遊 2026", Color: "#94a3b8", IsActive: true}) || len(travel.ID) != 32 {
		t.Errorf("%+v", travel)
	}
	work := testapi.Read[tags.Tag](t, a.Do("u", "POST", "/api/tags", `{"name":"Work","color":"#ABCDEF"}`), 201)
	a.Want("u", "POST", "/api/tags", `{"name":"ｗｏｒｋ"}`, 409, `{"error":"標籤名稱已存在","code":"TagNameDuplicate"}`)
	a.Want("u", "POST", "/api/tags", `{}`, 400, `{"error":"標籤名稱不可為空","code":"ValidationError","field":"name"}`)
	a.Want("u", "POST", "/api/tags", `{"name":"0123456789012345678901234567890"}`, 400, `{"error":"標籤名稱最多 30 字","code":"ValidationError","field":"name"}`)
	a.Want("u", "POST", "/api/tags", `{"name":"a","color":false}`, 400, `{"error":"顏色格式不正確","code":"ValidationError","field":"color"}`)
	a.Want("", "GET", "/api/tags", "", 401, `{"error":"未登入"}`)

	path := "/api/tags/" + work.ID
	body := func(name, color string, active bool) string {
		return fmt.Sprintf(`{"id":%q,"name":%q,"color":%q,"isActive":%v}`, work.ID, name, color, active)
	}
	a.Want("u", "PATCH", path, `{"isActive":0}`, 200, body("Work", "#ABCDEF", false))
	a.Want("u", "PUT", path, `{"name":"工作","color":"#000000"}`, 200, body("工作", "#000000", false))
	a.Want("u", "PATCH", path, `{"name":"旅遊 2026"}`, 409, `{"error":"標籤名稱已存在","code":"TagNameDuplicate"}`)
	a.Want("u", "PATCH", path, `{"name":" 工作 ","isActive":"x"}`, 200, body("工作", "#000000", true)) // 改回自己的名稱不算重複
	a.Want("u", "PATCH", path, `{"name":null}`, 400, `{"error":"標籤名稱不可為空","code":"ValidationError","field":"name"}`)
	a.Want("u", "PATCH", path, `{"color":""}`, 400, `{"error":"顏色格式不正確","code":"ValidationError","field":"color"}`)
	a.Want("other", "PATCH", path, `{"isActive":false}`, 404, `{"error":"標籤不存在","code":"NotFound"}`)
	if key := testdb.One[string](t, s, "SELECT name_key FROM transaction_tags WHERE id = $1", work.ID); key != "工作" {
		t.Errorf("比對鍵是 %q", key)
	}

	seedTransaction(t, s, "t1", "expense", 100, "2026-01-05")
	link(t, s, "t1", work.ID)
	a.Want("u", "GET", "/api/tags", "", 200, fmt.Sprintf(
		`[{"id":%q,"name":"工作","color":"#000000","isActive":true,"usageCount":1},{"id":%q,"name":"旅遊 2026","color":"#94a3b8","isActive":true,"usageCount":0}]`, work.ID, travel.ID))
	a.Want("other", "DELETE", path, "", 404, `{"error":"標籤不存在","code":"NotFound"}`)
	a.Want("u", "DELETE", path, "", 200, `{"ok":true,"unlinked":1}`)
	a.Want("u", "DELETE", path, "", 404, `{"error":"標籤不存在","code":"NotFound"}`)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions"); n != 1 {
		t.Error("刪除標籤不可影響交易")
	}
}

func TestStats(t *testing.T) {
	s, a := setup(t)
	seedTag(t, s, "u", "a", 1)
	seedTag(t, s, "u", "b", 0)
	seedTag(t, s, "other", "x", 1)
	for id, c := range map[string]struct {
		kind   string
		amount float64
		date   string
	}{
		"t1": {"expense", 100, "2026-01-05"}, "t2": {"expense", 50, "2026-02-05"}, "t3": {"income", 30, "2026-02-06"},
		"hidden": {"expense", 7, "2026-01-05"}, "fee": {"expense", 8, "2026-01-05"}, "transfer": {"transfer_out", 9, "2026-01-05"},
	} {
		seedTransaction(t, s, id, c.kind, c.amount, c.date)
		link(t, s, id, "a")
	}
	link(t, s, "t1", "b")
	testdb.Exec(t, s, "UPDATE transactions SET exclude_from_stats = 1 WHERE id = 'hidden'")
	testdb.Exec(t, s, "UPDATE transactions SET is_fx_fee = 1 WHERE id = 'fee'")
	testdb.Exec(t, s, "UPDATE transactions SET twd_amount = NULL, category_id = '' WHERE id = 't2'")
	const note = `"note":"合計為去重後金額（每筆交易只計一次），不等於各標籤小計相加；已排除「排除統計」交易，且不含轉帳、信用卡還款與股利。"`
	a.Want("u", "GET", "/api/tags/stats?tagIds=b,a,%20a&tagMode=ALL", "", 200, func() string {
		order := testapi.Read[tags.Stats](t, a.Do("u", "GET", "/api/tags/stats", ""), 200).PerTag // 小計依資料庫讀出的順序
		rows := map[string]string{
			"a": `{"tagId":"a","expense":150,"income":30,"count":3}`, "b": `{"tagId":"b","expense":100,"income":0,"count":1}`,
		}
		return `{"perTag":[` + rows[order[0].TagID] + "," + rows[order[1].TagID] + `],"combined":{"expense":100,"income":0,"count":1},
			"crossAnalysis":[{"month":"2026-01","categoryId":"c1","expense":100,"income":0,"count":1}],"mode":"all",` + note + `}`
	}())
	a.Want("u", "GET", "/api/tags/stats?dateFrom=2026-02-05&dateTo=2026-02-05", "", 200,
		`{"perTag":[{"tagId":"a","expense":50,"income":0,"count":1}],"combined":{"expense":50,"income":0,"count":1},
			"crossAnalysis":[{"month":"2026-02","categoryId":null,"expense":50,"income":0,"count":1}],"mode":"any",`+note+`}`)
	a.Want("u", "GET", "/api/tags/stats?dateFrom=2027-01-01", "", 200,
		`{"perTag":[],"combined":{"expense":0,"income":0,"count":0},"crossAnalysis":[],"mode":"any",`+note+`}`)
	a.Want("u", "GET", "/api/tags/stats?tagIds=x", "", 400, `{"error":"標籤不存在或無權限","code":"TagNotFound"}`)
}
