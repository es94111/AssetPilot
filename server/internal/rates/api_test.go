package rates_test

import (
	"context"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// signedIn 代替登入與帳本檢查，那兩部分由 auth、ledger 的測試和雙站比對負責。
type signedIn struct{ auth.Identity }

func (s signedIn) Authenticate(*http.Request) (auth.Identity, error)     { return s.Identity, nil }
func (signedIn) CheckAdmin(*http.Request, auth.Identity, bool) error     { return nil }
func (signedIn) IsDataPath(string) bool                                  { return false }
func (signedIn) PersonalJobs(*http.Request, auth.Identity) (bool, error) { return true, nil }
func (s signedIn) Resolve(*http.Request, auth.Identity, bool) (auth.Identity, error) {
	return s.Identity, nil
}
func (signedIn) Audit(context.Context, *http.Request, auth.Identity, string) error { return nil }

type roundTrip func(*http.Request) (*http.Response, error)

func (f roundTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

const secret = "fx-test-key"

type fixture struct {
	http.Handler
	d     *core.Deps
	ms    atomic.Int64 // 目前時間
	calls atomic.Int64 // 向匯率服務查詢的次數
	reply atomic.Value // 匯率服務回應的內容，空字串代表斷線
}

func setup(s *store.Store, id auth.Identity) *fixture {
	f := new(fixture)
	f.ms.Store(1_798_000_000_123)
	f.reply.Store(`{"result":"success","conversion_rates":{"TWD":1,"USD":0.03125,"JPY":4.8,"EUR":0.03}}`)
	who := signedIn{id}
	f.d = &core.Deps{
		Store: s, Log: slog.New(slog.DiscardHandler), Env: config.FromMap(map[string]string{"EXCHANGE_RATE_API_KEY": secret}),
		Now: func() time.Time { return time.UnixMilli(f.ms.Load()) }, Access: &access.Guard{Auth: who, Ledgers: who},
		HTTP: &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
			f.calls.Add(1)
			if r.URL.String() != "https://v6.exchangerate-api.com/v6/"+secret+"/latest/TWD" {
				return nil, errors.New("網址不正確")
			}
			time.Sleep(20 * time.Millisecond)
			body := f.reply.Load().(string)
			if body == "" {
				return nil, errors.New("斷線")
			}
			return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}, nil
		})},
	}
	rt := httpapi.NewRouter("fx", http.NotFoundHandler())
	rates.Register(rt, f.d)
	f.Handler = rt
	return f
}

func (f *fixture) do(t *testing.T, method, path, body string) (int, string) {
	t.Helper()
	w := httptest.NewRecorder()
	f.ServeHTTP(w, httptest.NewRequestWithContext(t.Context(), method, "/api/exchange-rates"+path, strings.NewReader(body)))
	return w.Code, w.Body.String()
}

func (f *fixture) check(t *testing.T, method, path, body string, status int, want string) {
	t.Helper()
	if code, got := f.do(t, method, path, body); code != status || got != want {
		t.Errorf("%s %s %s\n得到 %d %s\n應為 %d %s", method, path, body, code, got, status, want)
	}
}

const (
	personal = `"settings":{"autoUpdate":false,"lastSyncedAt":0}}`
	badCode  = `{"error":"幣別格式不正確（需為 3 碼英文字母）"}`
	absent   = `{"code":"NotFound","error":"匯率不存在"}`
)

func TestRateEndpoints(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('other', 'USD', '9', 1, 1)")
	f := setup(s, auth.Identity{OwnerID: "u", ActorID: "u"})
	f.check(t, "GET", "", "", 200, `{"rates":[{"currency":"TWD","rateToTwd":1}],`+personal)
	for body, want := range map[string]string{
		``: `{"error":"請提供匯率資料"}`, `{"rates":[]}`: `{"error":"請提供匯率資料"}`, `{"rates":{}}`: `{"error":"請提供匯率資料"}`,
		`{"rates":[{"currency":"US","rateToTwd":1}]}`: badCode, `{"rates":["USD"]}`: badCode,
		`{"rates":[{"currency":"abc","rateToTwd":-1}]}`:                                   `{"currency":"ABC","error":"不是有效的 ISO 4217 幣別代碼"}`,
		`{"rates":[{"currency":"TWD","rateToTwd":1}]}`:                                    `{"error":"幣別重複：TWD"}`,
		`{"rates":[{"currency":"USD","rateToTwd":1},{"currency":" usd ","rateToTwd":0}]}`: `{"error":"幣別重複：USD"}`,
		`{"rates":[{"currency":"USD"}]}`:                                                  `{"error":"USD 匯率格式不正確"}`,
		`{"rates":[{"currency":"USD","rateToTwd":1000000}]}`:                              `{"error":"USD 匯率格式不正確"}`,
	} {
		f.check(t, "PUT", "", body, 400, want)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM exchange_rates WHERE user_id = 'u'"); n != 0 {
		t.Errorf("輸入錯誤仍寫入 %d 筆", n)
	}
	f.check(t, "PUT", "", `{"rates":[null]}`, 500, `{"error":"伺服器發生錯誤，請稍後再試"}`)
	f.check(t, "PUT", "", `{"rates":[{"currency":"usd","rateToTwd":"32.50"},{"currency":"JPY","rateToTwd":0.0000002}]}`, 200,
		`{"rates":[{"currency":"JPY","rateToTwd":2e-7},{"currency":"TWD","rateToTwd":1},{"currency":"USD","rateToTwd":32.5}],`+personal)
	if got := testdb.One[string](t, s, `SELECT string_agg(currency || '=' || rate_to_twd || '/' || is_manual || '/' || updated_at, ' ' ORDER BY currency)
		FROM exchange_rates WHERE user_id = 'u'`); got != "JPY=2e-7/1/1798000000123 TWD=1/1/1798000000123 USD=32.5/1/1798000000123" {
		t.Errorf("存成 %s", got)
	}
	f.check(t, "PUT", "", `{"rates":[{"currency":"USD","rateToTwd":31}]}`, 200,
		`{"rates":[{"currency":"TWD","rateToTwd":1},{"currency":"USD","rateToTwd":31}],`+personal)

	f.check(t, "GET", "/usd", "", 200, `{"currency":"USD","rateToTwd":31,"updatedAt":1798000000123,"isManual":true}`)
	f.check(t, "GET", "/TWD", "", 200, `{"currency":"TWD","rateToTwd":1,"updatedAt":0,"isManual":true}`)
	f.check(t, "GET", "/JPY", "", 404, absent)
	f.check(t, "GET", "/ABC", "", 400, badCode)
	f.check(t, "PUT", "/ABC", `{"rateToTwd":1}`, 400, badCode)
	f.check(t, "PUT", "/TWD", `{"rateToTwd":1}`, 400, `{"error":"TWD 匯率固定為 1，不可修改"}`)
	f.check(t, "PUT", "/EUR", `{"rateToTwd":null}`, 400, `{"error":"EUR 匯率格式不正確"}`)
	f.check(t, "PUT", "/EUR", `{"rateToTwd":"34.2"}`, 200, `{"currency":"EUR","rateToTwd":34.2,"updatedAt":1798000000123,"isManual":true}`)
	f.check(t, "DELETE", "/TWD", "", 400, `{"error":"TWD 匯率固定為 1，不可刪除"}`)
	f.check(t, "DELETE", "/eur", "", 200, `{"ok":true}`)
	f.check(t, "DELETE", "/EUR", "", 404, absent)
	f.check(t, "GET", "/settings", "", 405, "")
	f.check(t, "PUT", "/refresh", "", 405, "")
	testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'GBP', 'abc', NULL, 0)")
	f.check(t, "GET", "/GBP", "", 200, `{"currency":"GBP","rateToTwd":null,"updatedAt":0,"isManual":false}`)
	if got := testdb.One[string](t, s, "SELECT rate_to_twd FROM exchange_rates WHERE user_id = 'other'"); got != "9" {
		t.Errorf("改到別人的匯率：%s", got)
	}
}

func TestSyncAndCache(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'JPY', '0.3', 1, 1)")
	f := setup(s, auth.Identity{OwnerID: "u", ActorID: "u"})
	service := rates.From(f.d)
	synced := func(at int64) string {
		return fmt.Sprintf(`"settings":{"autoUpdate":false,"lastSyncedAt":%d},"updatedAt":%d,"message":`, at, at)
	}
	start := f.ms.Load()
	f.check(t, "POST", "/refresh", `{"currencies":["usd","XAU",null,"bad!","XAU","ABC"]}`, 200,
		`{"rates":[{"currency":"JPY","rateToTwd":0.20833333},{"currency":"TWD","rateToTwd":1},{"currency":"USD","rateToTwd":32}],`+
			synced(start)+`"已更新 2 筆匯率；XAU、ABC 因不被全球 API 支援而無法自動更新，可手動輸入匯率"}`)
	if got := service.Snapshot(); len(got) != 2 || got["USD"] != (rates.Cached{Rate: "32", FetchedAt: start}) {
		t.Errorf("快照 %v", got)
	}
	if n := testdb.One[int](t, s, "SELECT sum(is_manual) FROM exchange_rates"); n != 0 {
		t.Error("同步後應全部改為自動匯率")
	}
	// 30 分鐘內共用快取，不再連線。剛好 30 分鐘就過期。
	f.reply.Store(`{"conversion_rates":{"USD":0.04,"JPY":5}}`)
	f.ms.Add(30*60_000 - 1)
	f.check(t, "POST", "/refresh", ``, 200, `{"rates":[{"currency":"JPY","rateToTwd":0.20833333},{"currency":"TWD","rateToTwd":1},{"currency":"USD","rateToTwd":32}],`+
		synced(start+30*60_000-1)+`"已更新 2 筆匯率"}`)
	if n := f.calls.Load(); n != 1 {
		t.Errorf("連線 %d 次，應為 1 次", n)
	}
	f.ms.Add(1)
	if len(service.Snapshot()) != 0 {
		t.Error("過期的匯率不應出現在快照")
	}
	// 斷線時沿用服務上一次的完整回應，和 Node 相同。
	f.reply.Store("")
	f.check(t, "POST", "/refresh", `{"currencies":["EUR"]}`, 200,
		`{"rates":[{"currency":"EUR","rateToTwd":33.33333333},{"currency":"JPY","rateToTwd":0.20833333},{"currency":"TWD","rateToTwd":1},{"currency":"USD","rateToTwd":32}],`+
			synced(start+30*60_000)+`"已更新 3 筆匯率"}`)
	if n := f.calls.Load(); n != 2 {
		t.Errorf("連線 %d 次，應為 2 次", n)
	}
}

func TestSyncOffline(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'USD', '30', 1, 1)")
	f := setup(s, auth.Identity{OwnerID: "u", ActorID: "u"})
	f.reply.Store("")
	f.check(t, "POST", "/refresh", `{}`, 200, `{"rates":[{"currency":"TWD","rateToTwd":1},{"currency":"USD","rateToTwd":30}],`+
		`"settings":{"autoUpdate":false,"lastSyncedAt":1798000000123},"updatedAt":1798000000123,`+
		`"message":"已更新 0 筆匯率；USD 因不被全球 API 支援而無法自動更新，可手動輸入匯率"}`)
}

func TestAutoUpdateSetting(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'USD', '30', 1, 1)")
	f := setup(s, auth.Identity{OwnerID: "u", ActorID: "u"})
	f.check(t, "PUT", "/settings", `{"autoUpdate":"yes"}`, 200, `{"success":true,"settings":{"autoUpdate":true,"lastSyncedAt":0}}`)
	usd := func(rate, at string) string {
		return `{"rates":[{"currency":"TWD","rateToTwd":1},{"currency":"USD","rateToTwd":` + rate + `}],"settings":{"autoUpdate":true,"lastSyncedAt":` + at + `}}`
	}
	f.check(t, "GET", "", "", 200, usd("32", "1798000000123"))
	testdb.Exec(t, s, "UPDATE exchange_rates SET rate_to_twd = '30' WHERE currency = 'USD'")
	f.ms.Add(30*60_000 - 1)
	f.check(t, "GET", "", "", 200, usd("30", "1798000000123")) // 還不到 30 分鐘
	f.ms.Add(1)
	f.check(t, "GET", "", "", 200, usd("32", "1798001800123"))
	f.check(t, "PUT", "/settings", `{}`, 200, `{"success":true,"settings":{"autoUpdate":false,"lastSyncedAt":1798001800123}}`)
}

func TestSharedLedgerHasNoSettings(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "owner")
	testdb.Exec(t, s, "INSERT INTO exchange_rate_settings (user_id, auto_update, last_synced_at, updated_at) VALUES ('owner', 1, 5, 1)")
	f := setup(s, auth.Identity{OwnerID: "owner", ActorID: "member", Ledger: &auth.LedgerAccess{ID: "l", Role: auth.RoleEditor, Shared: true}})
	f.check(t, "GET", "", "", 200, `{"rates":[{"currency":"TWD","rateToTwd":1}],"settings":{"autoUpdate":false,"lastSyncedAt":0,"sharedLedger":true}}`)
	f.check(t, "PUT", "/settings", `{"autoUpdate":false}`, 403, `{"error":"共享帳本不支援個人匯率自動更新設定"}`)
	if f.calls.Load() != 0 {
		t.Error("共用帳本不應自動更新匯率")
	}
}

// 20 個人同時同步，只向匯率服務查詢一次。
func TestSyncFetchesOnce(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, s, "u")
	testdb.Warm(t, s, testdb.Workers)
	f := setup(s, auth.Identity{OwnerID: "u", ActorID: "u"})
	got := testdb.Statuses(testdb.Contend(t, s, f, func(int) *http.Request {
		return httptest.NewRequestWithContext(t.Context(), "POST", "/api/exchange-rates/refresh", strings.NewReader(`{"currencies":["USD","JPY"]}`))
	}))
	if got[200] != testdb.Workers || f.calls.Load() != 1 {
		t.Errorf("回應 %v，連線 %d 次，應全部成功且只連線一次", got, f.calls.Load())
	}
}

// 同步會先讀出已有的幣別再寫回去。使用者同時刪除的幣別，不能又被同步加回來。
func TestSyncKeepsDeletions(t *testing.T) {
	codes := strings.Fields("USD JPY EUR GBP CNY HKD KRW AUD CAD CHF")
	testdb.LockCases(t, nil, func(t *testing.T, s *store.Store, locked bool) {
		testdb.User(t, s, "u")
		f := setup(s, auth.Identity{OwnerID: "u", ActorID: "u"})
		all := map[string]float64{}
		for _, code := range codes {
			all[code] = 0.5
		}
		reply, err := json.Marshal(map[string]any{"conversion_rates": all})
		if err != nil {
			t.Fatal(err)
		}
		f.reply.Store(string(reply))
		if code, body := f.do(t, "POST", "/refresh", `{"currencies":["`+strings.Join(codes, `","`)+`"]}`); code != 200 {
			t.Fatal(code, body)
		}
		// 同步讀完已有的幣別後停在寫入台幣那一列，這時才刪除，刪完再讓同步繼續。
		waiting, release := hold(t, s, "SELECT FROM exchange_rates WHERE currency = 'TWD'")
		var syncs, deletes sync.WaitGroup
		responses := make([]*httptest.ResponseRecorder, 2*len(codes))
		send := func(i int, method, path string) {
			responses[i] = httptest.NewRecorder()
			f.ServeHTTP(responses[i], httptest.NewRequestWithContext(t.Context(), method, "/api/exchange-rates"+path, nil))
		}
		for i := range codes {
			syncs.Go(func() { send(i, "POST", "/refresh") })
		}
		waiting(len(codes))
		for i, code := range codes {
			deletes.Go(func() { send(len(codes)+i, "DELETE", "/"+code) })
		}
		if locked {
			waiting(2 * len(codes)) // 刪除也要排隊
		} else {
			deletes.Wait()
		}
		release()
		syncs.Wait()
		deletes.Wait()
		got := testdb.Statuses(responses)
		left := testdb.One[int](t, s, "SELECT count(*) FROM exchange_rates WHERE currency <> 'TWD'")
		t.Logf("上鎖=%v：%v，刪除後又出現 %d 種", locked, got, left)
		if locked && (got[200] != testdb.Workers || left != 0) {
			t.Errorf("應全部成功且不留下刪除的幣別，得到 %v、%d 種", got, left)
		}
		if !locked && left != len(codes) {
			t.Error("對照組沒有重現刪除後又出現，這個測試抓不到問題")
		}
	})
}
