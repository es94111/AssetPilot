package push

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func active(t *testing.T, s *store.Store, user string) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM web_push_subscriptions WHERE user_id = $1 AND disabled_at = 0", user)
}

func TestSameEventIsSentOnce(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	subscribe(t, s, "u1", device1("a"))
	event := dividendEvent("d1")
	if out := send(t, s, "u1", event); out.status != statusCompleted || out.delivered != 1 {
		t.Fatalf("得到 %+v", out)
	}
	if out := send(t, s, "u1", event); out.status != statusDuplicate || to.count() != 1 {
		t.Errorf("第二次得到 %+v，共送出 %d 則", out, to.count())
	}
	row := testdb.One[string](t, db, "SELECT sent_at_utc || '/' || send_status || '/' || delivered || '/' || error_message FROM web_push_send_log")
	if row != "2026-12-22T04:00:00.000Z/success/1/" {
		t.Errorf("發送紀錄 %s", row)
	}
	if got := testdb.One[int64](t, db, "SELECT last_success_at FROM web_push_subscriptions"); got != noon.UnixMilli() {
		t.Errorf("最後成功時間 %d", got)
	}
}

func TestDisabledCategoryIsNotConsumed(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	subscribe(t, s, "u1", device1("a"))
	set := func(on bool) {
		if _, err := s.setPreferences(t.Context(), "u1", map[string]bool{dividend: on}); err != nil {
			t.Fatal(err)
		}
	}
	set(false)
	event := dividendEvent("d1")
	if out := send(t, s, "u1", event); out.status != statusDisabled || recorded(t, db, event) != 0 {
		t.Errorf("關閉時得到 %+v", out)
	}
	if out := send(t, s, "u1", billDueEvent("a", "2026-12-22")); out.status != statusCompleted {
		t.Errorf("其他種類不受影響，得到 %+v", out)
	}
	set(true)
	if out := send(t, s, "u1", event); out.status != statusCompleted || to.count() != 2 {
		t.Errorf("重新開啟後得到 %+v", out)
	}
}

func TestWithoutSubscriptionEventIsKept(t *testing.T) {
	t.Parallel()
	s, _, db := setup(t)
	event := dividendEvent("d1")
	if out := send(t, s, "u1", event); out.status != statusNoSubscription || recorded(t, db, event) != 0 {
		t.Fatalf("得到 %+v", out)
	}
	subscribe(t, s, "u1", device1("a"))
	if out := send(t, s, "u1", event); out.status != statusCompleted {
		t.Errorf("之後訂閱仍應收到，得到 %+v", out)
	}
}

// INT-08：推播服務回 404 或 410 時刪除訂閱。
func TestExpiredSubscriptionsAreRemoved(t *testing.T) {
	t.Parallel()
	for _, status := range []int{http.StatusNotFound, http.StatusGone} {
		s, to, db := setup(t)
		subscribe(t, s, "u1", device1("a"))
		subscribe(t, s, "u1", device1("b"))
		to.reply(status, nil)
		event := dividendEvent("d1")
		if out := send(t, s, "u1", event); out.status != statusFailed || out.expired != 2 || active(t, db, "u1") != 0 {
			t.Errorf("%d 得到 %+v", status, out)
		}
		if out := send(t, s, "u1", event); out.status != statusNoSubscription || recorded(t, db, event) != 1 {
			t.Errorf("清理也算送過一次，得到 %+v", out)
		}
	}
}

func TestRepeatedFailuresDisable(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	subscribe(t, s, "u1", device1("a"))
	to.reply(http.StatusInternalServerError, nil)
	for i := range 5 {
		if got := testdb.One[int](t, db, "SELECT failure_count FROM web_push_subscriptions"); got != i || active(t, db, "u1") != 1 {
			t.Fatalf("第 %d 次之前失敗次數是 %d", i+1, got)
		}
		if out := send(t, s, "u1", dividendEvent(strings.Repeat("d", i+1))); out.status != statusFailed || out.failed != 1 {
			t.Fatalf("得到 %+v", out)
		}
	}
	if active(t, db, "u1") != 0 || testdb.One[int64](t, db, "SELECT disabled_at FROM web_push_subscriptions") != noon.UnixMilli() {
		t.Error("連續失敗五次應停用")
	}
	if out := send(t, s, "u1", dividendEvent("other")); out.status != statusNoSubscription || to.count() != 5 {
		t.Errorf("停用後不再發送，得到 %+v", out)
	}
	if got := testdb.One[string](t, db, "SELECT DISTINCT send_status || '/' || delivered || '/' || error_message FROM web_push_send_log"); got != "failed/0/Received unexpected push service response" {
		t.Errorf("發送紀錄 %s", got)
	}
}

// 失敗的通知不自動重試，避免逾時後其實已送達的通知重複出現。
func TestFailedEventIsNotRetried(t *testing.T) {
	t.Parallel()
	s, to, _ := setup(t)
	subscribe(t, s, "u1", device1("a"))
	to.reply(0, errors.New("connection reset"))
	event := dividendEvent("d1")
	if out := send(t, s, "u1", event); out.status != statusFailed || out.reason() != "connection reset" {
		t.Errorf("得到 %+v", out)
	}
	to.reply(201, nil)
	if out := send(t, s, "u1", event); out.status != statusDuplicate || to.count() != 1 {
		t.Errorf("得到 %+v", out)
	}
}

func TestReasonsAreJoined(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	for _, name := range []string{"a", "b", "c", "d"} {
		subscribe(t, s, "u1", device1(name))
	}
	to.reply(0, errors.New(strings.Repeat("錯", 200)))
	if out := send(t, s, "u1", dividendEvent("d1")); out.failed != 4 || len(out.reasons) != 3 {
		t.Errorf("得到 %+v", out)
	}
	want := string([]rune(strings.Repeat(strings.Repeat("錯", 200)+"；", 3))[:500])
	if got := testdb.One[string](t, db, "SELECT error_message FROM web_push_send_log"); got != want {
		t.Errorf("紀錄有 %d 字", len([]rune(got)))
	}
}

// inflight 讓發送停在推播服務，act 做完才回覆 status。
func inflight(t *testing.T, s *Service, to *service, user string, status int, act func()) result {
	t.Helper()
	started, release := make(chan struct{}), make(chan struct{})
	to.mu.Lock()
	to.answer = func(message) (int, error) { close(started); <-release; return status, nil }
	to.mu.Unlock()
	done := make(chan result)
	go func() {
		out, err := s.dispatch(t.Context(), testKeys, user, dividendEvent("inflight"))
		if err != nil {
			t.Error(err)
		}
		done <- out
	}()
	<-started
	to.reply(201, nil)
	act()
	close(release)
	return <-done
}

// 發送途中裝置換人登入時，舊使用者的結果不能動到新使用者的訂閱。
func TestReassignedWhileSending(t *testing.T) {
	t.Parallel()
	for status, want := range map[int]string{http.StatusGone: "失效", http.StatusCreated: "成功", http.StatusInternalServerError: "失敗"} {
		s, to, db := setup(t)
		testdb.User(t, db, "u2")
		subscribe(t, s, "u1", device1("shared"))
		out := inflight(t, s, to, "u1", status, func() { subscribe(t, s, "u2", device1("shared")) })
		row := testdb.One[string](t, db, "SELECT user_id || '/' || disabled_at || '/' || failure_count || '/' || last_success_at FROM web_push_subscriptions")
		if out.status != statusNoSubscription || row != "u2/0/0/0" || recorded(t, db, dividendEvent("inflight")) != 0 {
			t.Errorf("%s：得到 %+v，訂閱 %s", want, out, row)
		}
	}
}

func TestLateSuccessRestoresSubscription(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	subscribe(t, s, "u1", device1("a"))
	testdb.Exec(t, db, "UPDATE web_push_subscriptions SET failure_count = 4")
	out := inflight(t, s, to, "u1", http.StatusCreated, func() {
		to.reply(500, nil)
		if out := send(t, s, "u1", dividendEvent("failing")); out.status != statusFailed || active(t, db, "u1") != 0 {
			t.Errorf("第五次失敗應停用，得到 %+v", out)
		}
	})
	if out.status != statusCompleted || active(t, db, "u1") != 1 || testdb.One[int](t, db, "SELECT failure_count FROM web_push_subscriptions") != 0 {
		t.Errorf("之後的成功應恢復訂閱，得到 %+v", out)
	}
}

// 關機或使用者離開時，已經開始的通知要送完並留下正確結果，不能誤記成失敗。
func TestCancelWhileSending(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	subscribe(t, s, "u1", device1("a"))
	subscribe(t, s, "u1", device1("b"))
	ctx, cancel := context.WithCancel(t.Context())
	to.mu.Lock()
	to.answer = func(message) (int, error) { cancel(); return 201, nil }
	to.mu.Unlock()
	out, err := s.dispatch(ctx, testKeys, "u1", dividendEvent("d1"))
	if err != nil || out.delivered != 2 {
		t.Errorf("得到 %+v：%v", out, err)
	}
	if got := testdb.One[string](t, db, "SELECT send_status || delivered FROM web_push_send_log"); got != "success1" {
		t.Errorf("發送紀錄 %s", got)
	}
}

func TestTestNotification(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	run := func() result {
		out, err := s.test(t.Context(), "u1")
		if err != nil {
			t.Fatal(err)
		}
		return out
	}
	if out := run(); out.status != statusNoSubscription {
		t.Errorf("得到 %+v", out)
	}
	subscribe(t, s, "u1", device1("a"))
	if first, second := run(), run(); first.status != statusCompleted || second.status != statusCompleted || to.count() != 2 {
		t.Errorf("每次按下都應送出，得到 %+v 與 %+v", first, second)
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM web_push_send_log"); n != 0 {
		t.Errorf("測試通知不留紀錄，得到 %d 筆", n)
	}
}

// 關機剛好發生在登記的時候，這一則仍要送出，不能只留下紀錄。
func TestCancelWhileClaiming(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	subscribe(t, s, "u1", device1("a"))
	gate, err := db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := gate.Exec(t.Context(), "LOCK TABLE web_push_send_log IN SHARE MODE"); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	done := make(chan result, 1)
	go func() {
		out, err := s.dispatch(ctx, testKeys, "u1", dividendEvent("d1"))
		if err != nil {
			t.Error(err)
		}
		done <- out
	}()
	for testdb.One[int](t, db, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'") == 0 {
		time.Sleep(10 * time.Millisecond)
	}
	cancel()
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	if out := <-done; out.status != statusCompleted || to.count() != 1 {
		t.Errorf("得到 %+v，送出 %d 則", out, to.count())
	}
}
