package push

import (
	"bytes"
	"fmt"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// mismatched 有一個金鑰相符的執行個體 good，和一個金鑰不同的 other。both 有瀏覽器與手機，web 只有瀏覽器。
func mismatched(t *testing.T) (db *store.Store, good *Service, goodPhones *gateway, browsers *service, other *Service, phones *gateway) {
	t.Helper()
	db = testdb.New(t)
	good, goodPhones = phoneService(t, db, phoneEnv())
	browsers = &service{}
	simulated(good, browsers)
	if _, ok := good.configured(t.Context()); !ok {
		t.Fatal("第一個執行個體應登記成功")
	}
	for _, u := range []string{"both", "web"} {
		testdb.User(t, db, u)
		testdb.Exec(t, db, `INSERT INTO stocks (id, user_id, symbol, name) VALUES ($1, $1, '2330', '台積電')`, u)
		testdb.Exec(t, db, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend) VALUES ($1, $1, $1, '2026-12-22', 10)`, u)
		subscribe(t, good, u, device1(u))
	}
	enroll(t, good, signIn(t, db, "both", "a"), android, fid1)
	env := phoneEnv()
	public, private, err := config.NewVAPIDKeys()
	if err != nil {
		t.Fatal(err)
	}
	env[publicKeyEnv], env[privateKeyEnv] = public, private
	other, phones = phoneService(t, db, env)
	return db, good, goodPhones, browsers, other, phones
}

// scanAt 在中午過後幾分鐘掃描一次。
func scanAt(t *testing.T, s *Service, minutes int) {
	t.Helper()
	s.d.Now = func() time.Time { return noon.Add(time.Duration(minutes) * time.Minute) }
	if _, err := s.RunAll(t.Context()); err != nil {
		t.Fatal(err)
	}
}

// 只有一個執行個體而金鑰又換過時，沒有別人會送。手機最多晚 15 分鐘，不能永遠收不到。
func TestMismatchedKeyStillReachesPhones(t *testing.T) {
	db, _, _, _, other, phones := mismatched(t)
	var logs bytes.Buffer
	other.d.Log = slog.New(slog.NewTextHandler(&logs, nil))
	for _, minutes := range []int{0, 5, 10} {
		scanAt(t, other, minutes)
	}
	if n := len(phones.take()); n != 0 || recorded(t, db, dividendEvent("both")) != 0 {
		t.Fatalf("還在等別的執行個體時就送出 %d 則", n)
	}
	// 等夠了，但推播服務忙碌：不用重新等 15 分鐘。
	phones.reply(503, "")
	scanAt(t, other, 15)
	if n := len(phones.take()); n != 1 || recorded(t, db, dividendEvent("both")) != 0 {
		t.Fatalf("等了 15 分鐘後送出 %d 則", n)
	}
	phones.answer = nil
	for _, minutes := range []int{20, 25, 60} {
		scanAt(t, other, minutes)
	}
	if n := len(phones.take()); n != 1 || recorded(t, db, dividendEvent("both")) != 1 {
		t.Errorf("恢復後送出 %d 則", n)
	}
	if recorded(t, db, dividendEvent("web")) != 0 {
		t.Error("只用瀏覽器的人沒有收到，卻記成送過")
	}
	if n := len(other.waits.since); n != 0 {
		t.Errorf("送完還記著 %d 則", n)
	}
	if text := logs.String(); strings.Count(text, "沒有可用的金鑰") != 1 || !strings.Contains(text, "15 分鐘") {
		t.Errorf("紀錄應只說明一次：%s", text)
	}
}

// 有金鑰相符的執行個體時，瀏覽器和手機都由它送，等再久也不會重複。
func TestMismatchedKeyYieldsToMatchingOne(t *testing.T) {
	_, good, goodPhones, browsers, other, phones := mismatched(t)
	scanAt(t, other, 0)
	scanAt(t, good, 6)
	for _, minutes := range []int{10, 16, 30} {
		scanAt(t, other, minutes)
	}
	if browsers.count() != 2 || len(goodPhones.take()) != 1 || len(phones.take()) != 0 || len(other.waits.since) != 0 {
		t.Errorf("瀏覽器收到 %d 則，還記著 %d 則", browsers.count(), len(other.waits.since))
	}
}

func TestWaitsStayBounded(t *testing.T) {
	var w waits
	at := func(i int) wait { return wait{"u", dividendEvent(fmt.Sprint(i))} }
	for i := range maxWaits + 5 {
		if w.over(at(i), noon) {
			t.Fatal("第一次看到就說等夠了")
		}
	}
	if len(w.since) != maxWaits {
		t.Fatalf("記了 %d 則", len(w.since))
	}
	if !w.over(at(0), noon.Add(patience)) || w.over(at(maxWaits), noon.Add(patience)) {
		t.Error("滿了之後，先來的仍要等得到，後來的還沒開始等")
	}
	if w.over(at(maxWaits), noon.Add(forgetWait)) || len(w.since) != 1 {
		t.Errorf("過期後還記著 %d 則", len(w.since))
	}
}

// 正式環境說權杖不對時，要另一個環境也說不對才怪裝置。
func TestAppleOtherEnvironmentDecides(t *testing.T) {
	for _, c := range []struct {
		name   string
		status int
		body   string
		left   int // 五則之後剩下幾支手機
		reason string
	}{
		{"金鑰不能用在測試環境", 403, `{"reason":"BadEnvironmentKeyInToken"}`, 1, "BadEnvironmentKeyInToken"},
		{"測試環境連不上", noReply, "", 1, "連線失敗"},
		{"測試環境說已經移除", 410, `{"reason":"Unregistered"}`, 0, ""},
		{"兩個環境都不認得", 400, `{"reason":"BadDeviceToken"}`, 0, badDeviceToken},
	} {
		t.Run(c.name, func(t *testing.T) {
			db := testdb.New(t)
			testdb.User(t, db, "u1")
			s, g := phoneService(t, db, phoneEnv())
			enroll(t, s, signIn(t, db, "u1", "a"), ios, iphone)
			g.answer = func(r call) (int, string) {
				if r.host == "api.push.apple.com" {
					return 400, `{"reason":"BadDeviceToken"}`
				}
				return c.status, c.body
			}
			first := send(t, s, "u1", dividendEvent("0"))
			if !strings.Contains(first.reason(), c.reason) || (first.expired == 1) != (c.status == 410) {
				t.Errorf("第一則 %+v", first)
			}
			for i := range 4 {
				send(t, s, "u1", dividendEvent(fmt.Sprint(i+1)))
			}
			if n := testdb.One[int](t, db, "SELECT count(*) FROM push_devices WHERE failure_count = 0"); n != c.left || testdb.One[int](t, db, "SELECT count(*) FROM push_devices") != c.left {
				t.Errorf("沒有失敗紀錄的剩下 %d 支，應為 %d 支", n, c.left)
			}
		})
	}
}

// 換權杖時就連不上 Google，通知還沒送出，所以下次再送不會重複。
func TestGoogleLoginUnreachableIsRetried(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
	g.noLogin = true
	if out := send(t, s, "u1", dividendEvent("d")); out.status != statusPostponed || recorded(t, db, dividendEvent("d")) != 0 || len(g.take()) != 0 {
		t.Errorf("連不上登入服務時 %+v", out)
	}
	g.noLogin = false
	if out := send(t, s, "u1", dividendEvent("d")); out.delivered != 1 {
		t.Errorf("恢復後 %+v", out)
	}
}

// 等忙碌的那支時會一直重送，被拒絕的另一支一則只能算一次，否則半小時就被刪掉。
func TestRetryCountsRefusalOnce(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
	enroll(t, s, signIn(t, db, "u1", "b"), ios, iphone)
	busy := true
	g.answer = func(r call) (int, string) {
		if strings.Contains(r.body, fid1) {
			return 400, badArgument
		}
		if busy {
			return 503, ""
		}
		return 0, ""
	}
	failures := func() int {
		return testdb.One[int](t, db, "SELECT failure_count FROM push_devices WHERE platform = 'android'")
	}
	for range maxFailures + 1 {
		if out := send(t, s, "u1", dividendEvent("d")); out.status != statusPostponed || failures() != 0 {
			t.Fatalf("忙碌時 %+v，累計 %d 次", out, failures())
		}
	}
	busy = false
	if out := send(t, s, "u1", dividendEvent("d")); out.delivered != 1 || failures() != 1 {
		t.Errorf("恢復後 %+v，累計 %d 次", out, failures())
	}
}

// 瀏覽器收到了，狀態卻寫不進資料庫：手機忙碌也不能重送，否則瀏覽器會收到兩次。
func TestBrowserWriteFailureIsNotRetried(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g := phoneService(t, db, phoneEnv())
	browser := &service{}
	simulated(s, browser)
	subscribe(t, s, "u1", device1("a"))
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
	testdb.Exec(t, db, `CREATE FUNCTION refuse() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'disk full'; END $$`)
	testdb.Exec(t, db, "CREATE TRIGGER refuse BEFORE UPDATE ON web_push_subscriptions FOR EACH ROW EXECUTE FUNCTION refuse()")
	g.reply(503, "")
	if out, err := s.dispatch(t.Context(), testKeys, "u1", dividendEvent("d")); err == nil || out.status != statusFailed || recorded(t, db, dividendEvent("d")) != 1 {
		t.Errorf("結果 %+v（%v）", out, err)
	}
}
