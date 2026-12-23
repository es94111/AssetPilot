package webhooks

import (
	"context"
	"encoding/json/v2"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// always 代替登入檢查，給直接呼叫內部函式的測試使用。
func always(context.Context, pgx.Tx) error { return nil }

const (
	testMaster = "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
	hookURL    = "https://example.com/hooks"
)

type fixture struct {
	*Service
	t   *testing.T
	db  *store.Store
	net *network
	ms  *atomic.Int64
}

// setup 建立一個由 Go 負責投遞的 Service。receive 是接收端，每次都先讀完內容。
func setup(t *testing.T, db *store.Store, receive http.HandlerFunc) *fixture {
	t.Helper()
	if receive == nil {
		receive = func(http.ResponseWriter, *http.Request) {}
	}
	n := newNetwork(t, receive)
	ms := new(atomic.Int64)
	ms.Store(testNow.UnixMilli())
	log := slog.New(slog.DiscardHandler)
	s := sender(n)
	s.d = &core.Deps{
		Env:   config.FromMap(map[string]string{"API_TOKEN_ENCRYPTION_KEY": testMaster, "ASSETPILOT_GO_JOBS": "push, webhook"}),
		Store: db, Log: log, Now: func() time.Time { return time.UnixMilli(ms.Load()) }, HTTP: n.https.Client(), Keys: keyring.Static{}, Tasks: tasks.New(log),
	}
	return &fixture{Service: s, t: t, db: db, net: n, ms: ms}
}

func (f *fixture) subscribe(user string, events ...any) string {
	f.t.Helper()
	created, _, err := f.create(f.t.Context(), always, user, hookURL, events)
	if err != nil {
		f.t.Fatal(err)
	}
	return created.ID
}

func (f *fixture) emit(user, txID string) int {
	f.t.Helper()
	n := 0
	err := f.db.InTx(f.t.Context(), func(tx pgx.Tx) (err error) {
		n, err = EmitTransactionEvent(f.t.Context(), tx, user, TransactionCreated, TransactionEventRow{ID: txID, Amount: 100}, f.d.NowMS())
		return err
	})
	if err != nil {
		f.t.Fatal(err)
	}
	return n
}

func (f *fixture) deliver() int {
	f.t.Helper()
	n, err := f.deliverDue(f.t.Context())
	if err != nil {
		f.t.Fatal(err)
	}
	return n
}

type stored struct {
	Status, Error, Response          string
	Attempts, Code, Retry, Delivered int64
}

func (f *fixture) stored(where string, args ...any) stored {
	f.t.Helper()
	var s stored
	err := f.db.Pool.QueryRow(f.t.Context(), `SELECT status, last_error, response_body, attempts, last_status_code, next_retry_at, delivered_at
		FROM webhook_deliveries WHERE `+where, args...).Scan(&s.Status, &s.Error, &s.Response, &s.Attempts, &s.Code, &s.Retry, &s.Delivered)
	if err != nil {
		f.t.Fatal(err)
	}
	return s
}

func newDB(t *testing.T) *store.Store {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	testdb.User(t, s, "u2")
	return s
}

func TestEmitQueuesOnlyMatchingSubscriptions(t *testing.T) {
	db := newDB(t)
	f := setup(t, db, nil)
	first := f.subscribe("u1", "transaction.created", "transaction.deleted")
	f.subscribe("u1", "transaction.deleted")
	paused := f.subscribe("u1", "transaction.created")
	f.subscribe("u2", "transaction.created")
	if _, ok, err := f.update(t.Context(), always, "u1", paused, jsin.Body{"active": false}); err != nil || !ok {
		t.Fatal(ok, err)
	}
	if n := f.emit("u1", "tx1"); n != 1 {
		t.Fatalf("寫入 %d 筆", n)
	}
	var id, sub, payload string
	if err := db.Pool.QueryRow(t.Context(), "SELECT id, subscription_id, payload FROM webhook_deliveries").Scan(&id, &sub, &payload); err != nil {
		t.Fatal(err)
	}
	want := `{"id":"` + id + `","type":"transaction.created","createdAt":"2026-12-23T04:26:40.123Z","data":{"id":"tx1","type":"","amount":100,"currency":"TWD","date":"","accountId":null,"categoryId":null,"note":""}}`
	if sub != first || payload != want {
		t.Errorf("%s\n%s\n應為\n%s", sub, payload, want)
	}
	if got := f.stored("true"); got != (stored{Status: "pending"}) {
		t.Errorf("%+v", got)
	}
	// 交易還原時事件一起消失。
	err := db.InTx(t.Context(), func(tx pgx.Tx) error {
		if n, err := EmitTransactionEvent(t.Context(), tx, "u1", TransactionCreated, TransactionEventRow{ID: "tx2"}, 1); err != nil || n != 1 {
			t.Error(n, err)
		}
		return io.EOF
	})
	if n := testdb.One[int](t, db, "SELECT count(*) FROM webhook_deliveries"); err != io.EOF || n != 1 { //nolint:errorlint // 原樣傳回的錯誤
		t.Errorf("還原後剩 %d 筆 %v", n, err)
	}
}

func TestDeliverySucceeds(t *testing.T) {
	db := newDB(t)
	var body, signature string
	f := setup(t, db, func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		body, signature = string(b), r.Header.Get("X-AssetPilot-Signature")
		_, _ = io.WriteString(w, "ok")
	})
	created, secret, err := f.create(t.Context(), always, "u1", hookURL, nil)
	if err != nil {
		t.Fatal(err)
	}
	f.emit("u1", "tx1")
	f.TriggerDelivery()
	f.d.Tasks.Wait()
	now := f.ms.Load()
	if got := f.stored("true"); got != (stored{Status: "success", Attempts: 1, Code: 200, Response: "ok", Delivered: now}) {
		t.Errorf("%+v", got)
	}
	if payload := testdb.One[string](t, db, "SELECT payload FROM webhook_deliveries"); body != payload || signature != sign(secret, payload, now/1000) {
		t.Errorf("送出 %s 簽章 %s", body, signature)
	}
	if at := testdb.One[int64](t, db, "SELECT last_success_at FROM webhook_subscriptions WHERE id = $1", created.ID); at != now {
		t.Errorf("last_success_at %d", at)
	}
	if n := f.deliver(); n != 0 {
		t.Error("成功的事件又送了一次")
	}
}

// INT-07：間隔 30 秒、2 分、8 分、32 分，第 5 次仍失敗就停止。
func TestRetriesThenGivesUp(t *testing.T) {
	db := newDB(t)
	var hits atomic.Int32
	f := setup(t, db, func(w http.ResponseWriter, _ *http.Request) {
		hits.Add(1)
		w.WriteHeader(503)
	})
	f.subscribe("u1", "transaction.created")
	f.emit("u1", "tx1")
	for i, wait := range []time.Duration{30 * time.Second, 2 * time.Minute, 8 * time.Minute, 32 * time.Minute} {
		now := f.ms.Load()
		if n := f.deliver(); n != 1 {
			t.Fatalf("第 %d 次處理 %d 筆", i+1, n)
		}
		if got := f.stored("true"); got != (stored{Status: "pending", Error: "HTTP 503", Attempts: int64(i) + 1, Code: 503, Retry: now + wait.Milliseconds()}) {
			t.Errorf("第 %d 次 %+v", i+1, got)
		}
		f.ms.Add(wait.Milliseconds() - 1)
		if n := f.deliver(); n != 0 {
			t.Errorf("第 %d 次還沒到期就重送", i+1)
		}
		f.ms.Add(1)
	}
	if at := testdb.One[int64](t, db, "SELECT last_failure_at FROM webhook_subscriptions"); at != 0 {
		t.Error("還會重試時不算失敗")
	}
	f.deliver()
	if got := f.stored("true"); got != (stored{Status: "failed", Error: "HTTP 503", Attempts: 5, Code: 503}) {
		t.Errorf("最後一次 %+v", got)
	}
	if at := testdb.One[int64](t, db, "SELECT last_failure_at FROM webhook_subscriptions"); at != f.ms.Load() {
		t.Errorf("last_failure_at %d", at)
	}
	f.ms.Add(time.Hour.Milliseconds())
	if n := f.deliver(); n != 0 || hits.Load() != 5 {
		t.Errorf("總共送了 %d 次", hits.Load())
	}
}

func TestPermanentFailures(t *testing.T) {
	const undecryptable = "無法解密簽章密鑰（請重新建立此 Webhook 訂閱）："
	for name, c := range map[string]struct {
		change  string
		status  int
		want    stored
		contact bool
	}{
		"4xx":    {"", 422, stored{Status: "failed", Error: "HTTP 422", Attempts: 1, Code: 422}, true},
		"訂閱已刪除":  {"DELETE FROM webhook_subscriptions", 200, stored{Status: "failed", Error: "訂閱已不存在"}, false},
		"密文損毀":   {"UPDATE webhook_subscriptions SET secret_encrypted = 'corrupted.corrupted.corrupted'", 200, stored{Status: "failed", Attempts: 1, Error: undecryptable + "Webhook 簽章密鑰格式無效"}, false},
		"內網網址":   {"UPDATE webhook_subscriptions SET url = 'https://10.0.0.5/'", 200, stored{Status: "failed", Attempts: 1, Error: "Webhook 目標網址未通過投遞前驗證：Webhook 目標網址不得指向本機或內部網路"}, false},
		"主密鑰已更換": {"UPDATE webhook_subscriptions SET secret_encrypted = 'AAECAwQFBgcICQoL.NQ0OKt6WJbBD5KRnDEYN4w==.eFCzYHRJnEovI5KGIJXYajP/G2lbMQkAn8HXYfA='", 200, stored{Status: "failed", Attempts: 1, Error: undecryptable + "Unsupported state or unable to authenticate data"}, false},
	} {
		t.Run(name, func(t *testing.T) {
			db := newDB(t)
			hits := 0
			f := setup(t, db, func(w http.ResponseWriter, _ *http.Request) { hits++; w.WriteHeader(c.status) })
			f.subscribe("u1", "transaction.created")
			f.emit("u1", "tx1")
			if c.change != "" {
				testdb.Exec(t, db, c.change)
			}
			f.deliver()
			got := f.stored("true")
			if name == "訂閱已刪除" { // Node 沒有清掉租約，照樣保留
				c.want.Retry = f.ms.Load() + 25_000
			}
			if got != c.want || (hits > 0) != c.contact {
				t.Errorf("%+v 連線 %d 次", got, hits)
			}
			f.ms.Add(time.Hour.Milliseconds())
			if n := f.deliver(); n != 0 {
				t.Error("永久失敗不應重試")
			}
		})
	}
}

// ASSETPILOT_GO_JOBS 沒有列出 webhook 時由 Node 投遞，Go 不能碰。
func TestNodeKeepsDeliveringByDefault(t *testing.T) {
	db := newDB(t)
	f := setup(t, db, func(http.ResponseWriter, *http.Request) { t.Error("不應投遞") })
	f.subscribe("u1", "transaction.created")
	f.d.Env = config.FromMap(map[string]string{"API_TOKEN_ENCRYPTION_KEY": testMaster, "ASSETPILOT_GO_JOBS": "push"})
	f.cooldown = From(f.d).cooldown
	if n := f.emit("u1", "tx1"); n != 1 {
		t.Errorf("事件仍要寫入，得到 %d", n)
	}
	f.TriggerDelivery()
	f.maintain(t.Context(), "", "")
	f.d.Tasks.Wait()
	if n := f.deliver(); n != 0 || f.stored("true") != (stored{Status: "pending"}) {
		t.Errorf("%d %+v", n, f.stored("true"))
	}
}

// 每一筆輪到時才開始租約，前一筆送得慢也不會用掉後一筆的時間。
func TestLeaseStartsWhenClaimed(t *testing.T) {
	db := newDB(t)
	var f *fixture
	var leases []int64
	f = setup(t, db, func(_ http.ResponseWriter, r *http.Request) {
		leases = append(leases, testdb.One[int64](t, db, "SELECT next_retry_at FROM webhook_deliveries WHERE id = $1", r.Header.Get("X-AssetPilot-Delivery"))-f.ms.Load())
		f.ms.Add(6000)
	})
	f.subscribe("u1", "transaction.created")
	f.emit("u1", "tx1")
	f.ms.Add(1)
	f.emit("u1", "tx2")
	if n := f.deliver(); n != 2 || len(leases) != 2 || leases[0] != 25_000 || leases[1] != 25_000 {
		t.Errorf("處理 %d 筆，租約剩 %v", n, leases)
	}
}

// 租約換人後不能蓋掉對方的狀態；關機或暫時讀不到金鑰時留到租約到期再送。
func TestInterruptedDeliveriesStayPending(t *testing.T) {
	db := newDB(t)
	var during func()
	f := setup(t, db, func(http.ResponseWriter, *http.Request) { during() })
	f.subscribe("u1", "transaction.created")
	f.emit("u1", "tx1")
	during = func() { testdb.Exec(t, db, "UPDATE webhook_deliveries SET next_retry_at = 5") }
	f.deliver()
	if got := f.stored("true"); got != (stored{Status: "pending", Retry: 5}) {
		t.Errorf("租約換人 %+v", got)
	}
	ctx, cancel := context.WithCancel(t.Context())
	during = cancel
	if _, err := f.deliverDue(ctx); err == nil {
		t.Error("關機時應回傳錯誤")
	}
	if got := f.stored("true"); got != (stored{Status: "pending", Retry: f.ms.Load() + 25_000}) {
		t.Errorf("關機 %+v", got)
	}
	f.ms.Add(25_000)
	keys := f.d.Keys
	f.d.Keys = offlineKeys{}
	if _, err := f.deliverDue(t.Context()); err == nil {
		t.Error("讀不到金鑰應回傳錯誤")
	}
	if got := f.stored("true"); got.Status != "pending" || got.Attempts != 0 {
		t.Errorf("讀不到金鑰 %+v", got)
	}
	f.ms.Add(25_000)
	f.d.Keys, during = keys, func() {}
	if f.deliver(); f.stored("true").Status != "success" {
		t.Errorf("恢復後 %+v", f.stored("true"))
	}
}

// Node 現有的問題，先照樣保留：回應含有 NUL 字元時 PostgreSQL 拒絕寫入，結果存不進去，
// 次數也不會增加，每次租約到期都會重送。決定修正時改這個測試。
func TestNULInResponseIsNeverRecorded(t *testing.T) {
	db := newDB(t)
	hits := 0
	f := setup(t, db, func(w http.ResponseWriter, _ *http.Request) { hits++; _, _ = io.WriteString(w, "a\x00b") })
	f.subscribe("u1", "transaction.created")
	f.emit("u1", "tx1")
	for range 2 {
		if _, err := f.deliverDue(t.Context()); err == nil {
			t.Error("應回報寫入失敗")
		}
		if got := f.stored("true"); got != (stored{Status: "pending", Retry: f.ms.Load() + 25_000}) {
			t.Errorf("%+v", got)
		}
		f.ms.Add(25_000)
	}
	if hits != 2 {
		t.Errorf("送了 %d 次", hits)
	}
}

type offlineKeys struct{ keyring.Static }

func (offlineKeys) Enabled(context.Context) (bool, error) { return false, store.ErrUnavailable }

func TestSecretsFollowTheKeyring(t *testing.T) {
	key := func(kid, secret string) keyring.Key { return keyring.Key{KID: kid, Secret: []byte(secret)} }
	d := &core.Deps{Env: config.FromMap(map[string]string{"API_TOKEN_ENCRYPTION_KEY": " " + testMaster + "\n"}), Keys: keyring.Static{}}
	old, err := EncryptSecret(t.Context(), d, "whsec_舊")
	if err != nil || strings.Count(old, ".") != 2 {
		t.Fatal(old, err)
	}
	if got, err := DecryptSecret(t.Context(), d, old); got != "whsec_舊" {
		t.Error(got, err)
	}
	// 啟用金鑰環後，新的用使用中的金鑰，舊的仍解得開。
	d.Keys = keyring.Static{
		Keys:       map[keyring.Purpose][]keyring.Key{keyring.PurposeAPIToken: {key("k_22222222", strings.Repeat("b", 32)), key("k_11111111", strings.Repeat("a", 32))}},
		LegacyKeys: map[keyring.Purpose][]keyring.Key{keyring.PurposeAPIToken: {key("legacy", testMaster)}},
	}
	fresh, err := EncryptSecret(t.Context(), d, "whsec_新")
	if err != nil || !strings.HasPrefix(fresh, "v1.k_22222222.") {
		t.Fatal(fresh, err)
	}
	previous, err := keyring.EncryptVersionedSecret("whsec_前", []byte(strings.Repeat("a", 32)), keyring.PurposeAPIToken, "k_11111111")
	if err != nil {
		t.Fatal(err)
	}
	for payload, want := range map[string]string{old: "whsec_舊", fresh: "whsec_新", previous: "whsec_前"} {
		if got, err := DecryptSecret(t.Context(), d, payload); got != want {
			t.Errorf("%q %v，應為 %q", got, err, want)
		}
	}
	d.Keys, d.Env = keyring.Static{}, config.FromMap(nil)
	if _, err := EncryptSecret(t.Context(), d, "x"); rejected(err) != (rejection{"尚未設定 Webhook 簽章密鑰的加密主密鑰", "EncryptionKeyMissing", 500}) {
		t.Error(err)
	}
}

// 資料庫裡的事件內容是合法的 JSON，接收端才讀得懂。
func TestPayloadIsJSON(t *testing.T) {
	payload, err := newEnvelope("e", TransactionDeleted, TransactionEventRow{Note: "a\xffb"}, 0).encode()
	var v map[string]any
	if err != nil || json.Unmarshal([]byte(payload), &v) != nil {
		t.Error(payload, err)
	}
}
