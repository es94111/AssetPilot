package push

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 同一則通知送到 Android 與 iPhone，內容不帶識別碼與金額，憑證與標頭符合 Google 和 Apple 的規定。
func TestPhonesReceiveEvents(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
	testdb.Exec(t, db, "UPDATE push_devices SET created_at = 1") // 固定順序
	enroll(t, s, signIn(t, db, "u1", "b"), ios, iphone)
	event := billDueEvent("secret-account-id", "2026-12-22")
	if out := send(t, s, "u1", event); out.status != statusCompleted || out.delivered != 2 {
		t.Fatalf("結果 %+v", out)
	}
	calls := g.take()
	if len(calls) != 2 {
		t.Fatalf("送出 %d 次", len(calls))
	}
	for _, c := range calls {
		if strings.Contains(c.body, "secret-account-id") || !strings.Contains(c.body, "信用卡今天結帳") {
			t.Errorf("內容 %s", c.body)
		}
	}
	google, apple := calls[0], calls[1]
	var sent struct {
		Message struct {
			FID     string            `json:"fid"`
			Data    map[string]string `json:"data"`
			Android map[string]string `json:"android"`
		} `json:"message"`
	}
	if err := json.Unmarshal([]byte(google.body), &sent); err != nil {
		t.Fatal(err)
	}
	m := sent.Message
	if google.path != "/v1/projects/asset-test/messages:send" || google.header.Get("Authorization") != "Bearer google-1" || m.FID != fid1 ||
		m.Android["priority"] != "HIGH" || m.Android["ttl"] != "43200s" || m.Data["target"] != "accounts" || m.Data["channel"] != billDue || len(m.Data["tag"]) != 43 {
		t.Errorf("送給 Google 的是 %s %v %s", google.path, google.header, google.body)
	}
	token, err := jwt.Parse(strings.TrimPrefix(apple.header.Get("Authorization"), "bearer "), func(*jwt.Token) (any, error) { return &appleKey.PublicKey, nil },
		jwt.WithValidMethods([]string{"ES256"}), jwt.WithIssuer("TEAM123456"), jwt.WithTimeFunc(func() time.Time { return noon }))
	if err != nil || token.Header["kid"] != "ABCDE12345" {
		t.Errorf("給 Apple 的憑證 %v %v", token, err)
	}
	if apple.host != "api.push.apple.com" || apple.path != "/3/device/"+iphone || apple.header.Get("apns-topic") != defaultTopic ||
		apple.header.Get("apns-push-type") != "alert" || apple.header.Get("apns-priority") != "10" || apple.header.Get("apns-expiration") != fmt.Sprint(noon.Add(12*time.Hour).Unix()) ||
		apple.header.Get("apns-collapse-id") != m.Data["tag"] || !strings.Contains(apple.body, `"target":"accounts"`) {
		t.Errorf("送給 Apple 的是 %s%s %v %s", apple.host, apple.path, apple.header, apple.body)
	}
	// 每則只送一次，權杖不用每次重換。
	if out := send(t, s, "u1", event); out.status != statusDuplicate || len(g.take()) != 0 {
		t.Errorf("重送的結果 %+v", out)
	}
	if send(t, s, "u1", budgetEvent("b", "2026-12")); g.tokens != 1 || !strings.Contains(g.take()[0].body, `"target":"budget"`) {
		t.Errorf("換了 %d 次權杖", g.tokens)
	}
}

const (
	unregistered = `{"error":{"code":404,"status":"NOT_FOUND","details":[{"@type":"type.googleapis.com/google.firebase.fcm.v1.FcmError","errorCode":"UNREGISTERED"}]}}`
	badArgument  = `{"error":{"code":400,"status":"INVALID_ARGUMENT","details":[{"@type":"type.googleapis.com/google.firebase.fcm.v1.FcmError","errorCode":"INVALID_ARGUMENT"},{"@type":"type.googleapis.com/google.rpc.BadRequest","fieldViolations":[{"field":"message.fid"}]}]}}`
)

// 只有推播服務明確說裝置失效時才刪除。設定錯誤和對方忙碌都不能怪到裝置頭上。
func TestPhoneFailures(t *testing.T) {
	for _, c := range []struct {
		name, platform string
		status         int
		body           string
		left           string // 剩下的裝置的失敗次數，空字串代表刪除
		calls          int
		again          bool // 沒有留下紀錄，下次掃描再送
	}{
		{"Android 已移除", android, 404, unregistered, "", 1, false},
		{"Firebase 專案不存在", android, 404, `{"error":{"code":404,"status":"NOT_FOUND"}}`, "0", 1, false},
		{"識別碼不對", android, 400, badArgument, "1", 1, false},
		{"欄位寫錯", android, 400, `{"error":{"status":"INVALID_ARGUMENT","details":[{"errorCode":"INVALID_ARGUMENT"},{"fieldViolations":[{"field":"message.data"}]}]}}`, "0", 1, false},
		{"沒有說哪裡不對", android, 400, `{"error":{"status":"INVALID_ARGUMENT","details":[{"errorCode":"INVALID_ARGUMENT"}]}}`, "0", 1, false},
		{"別的專案", android, 403, `{"error":{"status":"PERMISSION_DENIED","details":[{"errorCode":"SENDER_ID_MISMATCH"}]}}`, "0", 1, false},
		{"Google 忙碌", android, 503, `<html>`, "0", 1, true},
		{"超過 Google 的用量", android, 429, `{"error":{"status":"RESOURCE_EXHAUSTED","details":[{"errorCode":"QUOTA_EXCEEDED"}]}}`, "0", 1, true},
		{"iPhone 失效後又登記過", ios, 410, `{"reason":"Unregistered","timestamp":1}`, "1", 1, false},
		{"iPhone 已移除", ios, 410, fmt.Sprintf(`{"reason":"Unregistered","timestamp":%d}`, noon.Add(time.Hour).UnixMilli()), "", 1, false},
		{"兩個環境都不認得", ios, 400, `{"reason":"BadDeviceToken"}`, "1", 2, false},
		{"APNS_TOPIC 填錯", ios, 400, `{"reason":"DeviceTokenNotForTopic"}`, "0", 1, false},
		{"金鑰不對", ios, 403, `{"reason":"InvalidProviderToken"}`, "0", 1, false},
		{"Apple 忙碌", ios, 500, `{"reason":"InternalServerError"}`, "0", 1, true},
		{"同一支 iPhone 送太快", ios, 429, `{"reason":"TooManyRequests"}`, "0", 1, true},
		{"憑證換得太快", ios, 429, `{"reason":"TooManyProviderTokenUpdates"}`, "0", 1, false},
	} {
		t.Run(c.name, func(t *testing.T) {
			db := testdb.New(t)
			testdb.User(t, db, "u1")
			s, g := phoneService(t, db, phoneEnv())
			token := map[string]string{android: fid1, ios: iphone}[c.platform]
			enroll(t, s, signIn(t, db, "u1", "a"), c.platform, token)
			g.reply(c.status, c.body)
			out := send(t, s, "u1", dividendEvent("d"))
			if want := map[bool]string{false: statusFailed, true: statusPostponed}[c.again]; out.status != want || len(g.take()) != c.calls {
				t.Errorf("結果 %+v", out)
			}
			left := testdb.One[string](t, db, "SELECT COALESCE(max(failure_count::text), '') FROM push_devices")
			if left != c.left {
				t.Errorf("剩下 %q，應為 %q", left, c.left)
			}
			if n := recorded(t, db, dividendEvent("d")); n == 1 == c.again {
				t.Errorf("留下 %d 筆紀錄", n)
			}
			message := testdb.One[string](t, db, "SELECT COALESCE(max(error_message), '') FROM web_push_send_log")
			if c.again {
				message = out.reason()
			}
			if strings.Contains(message, token) || strings.Contains(message, "google-") || (c.left != "" && message == "") {
				t.Errorf("紀錄是 %q", message)
			}
		})
	}
}

func TestPhoneRecovers(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)

	// 存取權杖提早失效時換一次新的。
	g.answer = func(c call) (int, string) {
		if c.header.Get("Authorization") == "Bearer google-1" {
			return 401, `{"error":{"status":"UNAUTHENTICATED"}}`
		}
		return 0, ""
	}
	if out := send(t, s, "u1", dividendEvent("1")); out.delivered != 1 || g.tokens != 2 {
		t.Errorf("換權杖後 %+v，換了 %d 次", out, g.tokens)
	}
	// 忙碌時當場不等，下次掃描再送。
	g.reply(503, "")
	g.take()
	if out := send(t, s, "u1", dividendEvent("2")); out.status != statusPostponed || len(g.take()) != 1 {
		t.Errorf("忙碌時 %+v", out)
	}
	g.answer = nil
	if out := send(t, s, "u1", dividendEvent("2")); out.delivered != 1 {
		t.Errorf("下次掃描 %+v", out)
	}
	// 斷線時不知道對方有沒有收到，不重送。紀錄裡也不能有網址。
	g.down = true
	if out := send(t, s, "u1", dividendEvent("4")); out.status != statusFailed || out.reason() != "手機推播連線失敗" {
		t.Errorf("斷線時 %+v", out)
	}
	g.down = false
	if out := send(t, s, "u1", dividendEvent("4")); out.status != statusDuplicate {
		t.Errorf("斷線後又送了一次：%+v", out)
	}

	// 連續被拒絕五次就刪除，成功一次就歸零。
	g.reply(400, badArgument)
	for i := range 4 {
		send(t, s, "u1", dividendEvent(fmt.Sprint("r", i)))
	}
	g.answer = nil
	send(t, s, "u1", dividendEvent("ok"))
	if n := testdb.One[int](t, db, "SELECT failure_count FROM push_devices"); n != 0 {
		t.Errorf("成功後失敗次數是 %d", n)
	}
	g.reply(400, badArgument)
	for i := range 5 {
		send(t, s, "u1", dividendEvent(fmt.Sprint("s", i)))
	}
	if got := enrolled(t, db); got != "" {
		t.Errorf("五次之後還有 %s", got)
	}
}

// 用 Xcode 裝的 App 屬於測試環境。App 不必知道，伺服器試過一次就會記住。
func TestAppleSandboxAndExpiredKey(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), ios, iphone)
	g.answer = func(c call) (int, string) {
		if c.host == "api.push.apple.com" {
			return 400, `{"reason":"BadDeviceToken"}`
		}
		return 0, ""
	}
	for i, want := range []int{2, 1} {
		if out := send(t, s, "u1", dividendEvent(fmt.Sprint(i))); out.delivered != 1 || len(g.take()) != want {
			t.Errorf("第 %d 則 %+v", i+1, out)
		}
	}
	// 正式環境不認得，測試環境剛好忙碌：還不知道權杖對不對，不能算裝置失敗。
	testdb.Exec(t, db, "UPDATE push_devices SET sandbox = 0")
	g.answer = func(c call) (int, string) {
		if c.host == "api.push.apple.com" {
			return 400, `{"reason":"BadDeviceToken"}`
		}
		return 503, `{"reason":"ServiceUnavailable"}`
	}
	if out := send(t, s, "u1", dividendEvent("busy")); out.status != statusPostponed || testdb.One[int](t, db, "SELECT failure_count FROM push_devices") != 0 {
		t.Errorf("測試環境忙碌時 %+v", out)
	}
	g.take()
	first := ""
	g.answer = func(c call) (int, string) {
		if token := c.header.Get("Authorization"); first == "" || first == token {
			first = token
			return 403, `{"reason":"ExpiredProviderToken"}`
		}
		return 0, ""
	}
	if out := send(t, s, "u1", dividendEvent("expired")); out.delivered != 1 || len(g.take()) != 2 {
		t.Errorf("憑證過期後 %+v", out)
	}
}

// 只設定手機、沒有瀏覽器推播的金鑰時，掃描照常進行。兩者都有時，瀏覽器與手機都會收到。
func TestPhonesWithoutBrowserKeys(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.Exec(t, db, "INSERT INTO web_push_vapid_config (id, public_key, created_at) VALUES (1, 'another-key', 1)")
	env := phoneEnv()
	env[publicKeyEnv], env[privateKeyEnv] = "", ""
	s, g := phoneService(t, db, env)
	testdb.Exec(t, db, `INSERT INTO stocks (id, user_id, symbol, name) VALUES ('s', 'u1', '2330', '台積電')`)
	testdb.Exec(t, db, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend) VALUES ('d', 'u1', 's', '2026-12-22', 10)`)
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
	if n, err := s.RunAll(t.Context()); err != nil || n != 1 || len(g.take()) != 1 {
		t.Errorf("掃描 %d 人（%v）", n, err)
	}

	testdb.Exec(t, db, "DELETE FROM web_push_vapid_config")
	both, g := phoneService(t, db, phoneEnv())
	browser := &service{}
	simulated(both, browser)
	subscribe(t, both, "u1", device1("browser"))
	if out := send(t, both, "u1", dividendEvent("both")); out.delivered != 2 || browser.count() != 1 || len(g.take()) != 1 {
		t.Errorf("兩種都有時 %+v", out)
	}
	browser.reply(500, nil)
	if out := send(t, both, "u1", dividendEvent("one")); out.status != statusCompleted || out.failed != 1 {
		t.Errorf("只有手機收到時 %+v", out)
	}
}

// 一則通知要送好幾支手機時，前面的可能花很久。輪到的時候已經登出或換人登入，就不能再送。
func TestPhoneIsCheckedBeforeEachSend(t *testing.T) {
	for name, change := range map[string]func(*testing.T, *Service, *store.Store){
		"登出": func(t *testing.T, _ *Service, db *store.Store) {
			testdb.Exec(t, db, "UPDATE login_sessions SET revoked_at = 5 WHERE id = 'b'")
		},
		"換人登入": func(t *testing.T, s *Service, db *store.Store) { enroll(t, s, signIn(t, db, "u2", "c"), android, fid2) },
		"太久沒有打開": func(t *testing.T, _ *Service, db *store.Store) {
			testdb.Exec(t, db, "UPDATE push_devices SET updated_at = 1")
		},
	} {
		t.Run(name, func(t *testing.T) {
			db := testdb.New(t)
			testdb.User(t, db, "u1")
			testdb.User(t, db, "u2")
			s, g := phoneService(t, db, phoneEnv())
			enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
			testdb.Exec(t, db, "UPDATE push_devices SET created_at = 1") // 固定順序
			enroll(t, s, signIn(t, db, "u1", "b"), android, fid2)
			g.answer = func(call) (int, string) { change(t, s, db); return 0, "" }
			out := send(t, s, "u1", dividendEvent("d"))
			if calls := g.take(); out.delivered != 1 || out.failed != 0 || len(calls) != 1 || !strings.Contains(calls[0].body, fid1) {
				t.Errorf("結果 %+v，送出 %d 次", out, len(calls))
			}
		})
	}
}

// 一支手機的狀態寫不進資料庫，其他手機仍要收到，紀錄也要說已經送達。
func TestPhoneWriteFailureDoesNotStopOthers(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
	testdb.Exec(t, db, "UPDATE push_devices SET created_at = 1")
	enroll(t, s, signIn(t, db, "u1", "b"), android, fid2)
	testdb.Exec(t, db, `CREATE FUNCTION refuse() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'disk full'; END $$`)
	testdb.Exec(t, db, "CREATE TRIGGER refuse BEFORE UPDATE ON push_devices FOR EACH ROW WHEN (OLD.token = '"+fid1+"') EXECUTE FUNCTION refuse()")
	out, err := s.dispatch(t.Context(), testKeys, "u1", dividendEvent("d"))
	if err == nil || out.delivered != 2 || len(g.take()) != 2 {
		t.Errorf("結果 %+v（%v）", out, err)
	}
	if got := testdb.One[string](t, db, "SELECT send_status || delivered || (error_message LIKE '%disk full%') FROM web_push_send_log"); got != "success1true" {
		t.Errorf("發送紀錄 %s", got)
	}
}

// 只有確定誰都沒收到、也還有機會送到時，才留到下次。第二支手機一直忙碌。
func TestPostponedOnlyWhenNobodyReceived(t *testing.T) {
	const wrongKey = `{"error":{"status":"PERMISSION_DENIED"}}`
	for _, c := range []struct {
		name    string
		first   int
		body    string
		browser int // 瀏覽器推播的回應，0 是沒有瀏覽器
		want    string
	}{
		{"另一支收到了", 200, "{}", 0, statusCompleted},
		{"另一支已經移除", 404, unregistered, 0, statusPostponed},
		{"另一支也忙碌", 503, "", 0, statusPostponed},
		{"另一支的設定有問題", 403, wrongKey, 0, statusPostponed},
		{"另一支的識別碼不對", 400, badArgument, 0, statusPostponed},
		{"另一支沒有回應，可能收到了", noReply, "", 0, statusFailed},
		{"瀏覽器收到了", 503, "", 201, statusCompleted},
		{"瀏覽器失敗，會累計次數", 503, "", 500, statusFailed},
		{"瀏覽器的訂閱已經失效", 503, "", 410, statusPostponed},
	} {
		t.Run(c.name, func(t *testing.T) {
			db := testdb.New(t)
			testdb.User(t, db, "u1")
			s, g := phoneService(t, db, phoneEnv())
			if c.browser != 0 {
				browser := &service{}
				browser.reply(c.browser, nil)
				simulated(s, browser)
				subscribe(t, s, "u1", device1("a"))
			}
			enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
			enroll(t, s, signIn(t, db, "u1", "b"), android, fid2)
			g.answer = func(r call) (int, string) {
				if strings.Contains(r.body, fid1) {
					return c.first, c.body
				}
				return 503, ""
			}
			out := send(t, s, "u1", dividendEvent("d"))
			if n := recorded(t, db, dividendEvent("d")); out.status != c.want || (n == 0) != (c.want == statusPostponed) {
				t.Errorf("結果 %+v，紀錄 %d 筆", out, n)
			}
		})
	}
}

// 金鑰和資料庫登記的不同時，這個執行個體送不到瀏覽器，也不能把事件登記成送過。
func TestMismatchedKeyLeavesBrowserEvents(t *testing.T) {
	db := testdb.New(t)
	for _, u := range []string{"both", "phone"} {
		testdb.User(t, db, u)
		testdb.Exec(t, db, `INSERT INTO stocks (id, user_id, symbol, name) VALUES ($1, $1, '2330', '台積電')`, u)
		testdb.Exec(t, db, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend) VALUES ($1, $1, $1, '2026-12-22', 10)`, u)
	}
	good, goodPhones := phoneService(t, db, phoneEnv())
	browser := &service{}
	simulated(good, browser)
	if _, ok := good.configured(t.Context()); !ok {
		t.Fatal("第一個執行個體應登記成功")
	}
	subscribe(t, good, "both", device1("a"))
	enroll(t, good, signIn(t, db, "both", "a"), android, fid1)
	enroll(t, good, signIn(t, db, "phone", "b"), android, fid2)

	env := phoneEnv()
	public, private, err := config.NewVAPIDKeys()
	if err != nil {
		t.Fatal(err)
	}
	env[publicKeyEnv], env[privateKeyEnv] = public, private
	other, otherPhones := phoneService(t, db, env)
	if _, err := other.RunAll(t.Context()); err != nil {
		t.Fatal(err)
	}
	if calls := otherPhones.take(); len(calls) != 1 || !strings.Contains(calls[0].body, fid2) {
		t.Errorf("金鑰不同的執行個體送出 %v", calls)
	}
	if _, err := good.RunAll(t.Context()); err != nil {
		t.Fatal(err)
	}
	if calls := goodPhones.take(); browser.count() != 1 || len(calls) != 1 || !strings.Contains(calls[0].body, fid1) {
		t.Errorf("金鑰相符的執行個體送到瀏覽器 %d 則、手機 %v", browser.count(), calls)
	}
}

// 讀不到登記的金鑰不等於沒有金鑰，這時什麼都不能登記成送過。
func TestKeyLookupFailureClaimsNothing(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.Exec(t, db, `INSERT INTO stocks (id, user_id, symbol, name) VALUES ('s', 'u1', '2330', '台積電')`)
	testdb.Exec(t, db, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend) VALUES ('d', 'u1', 's', '2026-12-22', 10)`)
	s, g := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
	testdb.Exec(t, db, "ALTER TABLE web_push_vapid_config RENAME TO away")
	if n, err := s.RunAll(t.Context()); err == nil || n != 0 || len(g.take()) != 0 || recorded(t, db, dividendEvent("d")) != 0 {
		t.Errorf("掃描 %d 人（%v）", n, err)
	}
	testdb.Exec(t, db, "ALTER TABLE away RENAME TO web_push_vapid_config")
	if n, err := s.RunAll(t.Context()); err != nil || n != 1 || len(g.take()) != 1 {
		t.Errorf("恢復後掃描 %d 人（%v）", n, err)
	}
}
