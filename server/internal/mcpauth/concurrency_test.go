package mcpauth

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 使用中的憑證上限是 20 組。已有 19 組時同時新增 20 組，只能成功 1 組。
func TestCredentialLimitUnderContention(t *testing.T) {
	testdb.LockCases(t, []string{"mcp_credentials"}, func(t *testing.T, db *store.Store, locked bool) {
		s := newSite(t, db)
		newUsers(t, db, "u1")
		testdb.Exec(t, db, `INSERT INTO mcp_credentials (id, user_id, name, token_hash, created_at, last_used_at, expires_at, revoked_at)
			SELECT i::text, 'u1', 'x', i::text, 1, 0, 0, 0 FROM generate_series(1, $1) i`, maxActiveCredentials-1)
		responses := testdb.Contend(t, db, s, func(int) *http.Request {
			return newRequest("POST", "/api/user/mcp-credentials", "u1", object{"name": "同時"})
		})
		got, saved := testdb.Statuses(responses), testdb.One[int](t, db, "SELECT count(*) FROM mcp_credentials")
		if locked && (got[201] != 1 || got[400] != testdb.Workers-1 || saved != maxActiveCredentials) {
			t.Errorf("回應 %v，存了 %d 組", got, saved)
		}
		if !locked && saved <= maxActiveCredentials {
			t.Error("對照組沒有超過上限，這個測試抓不到問題")
		}
		if body := decode(t, responses[0]); responses[0].Code == 400 && body["error"] != errTooManyCredentials.Error() {
			t.Errorf("超過上限的訊息是 %v", body)
		}
	})
}

// CON-07：同一個授權碼同時兌換 20 次，只成功 1 次。
//
// 靠的是 UPDATE 的更新筆數，拿掉諮詢鎖也必須成立，因為過渡期 Node 不會上這把鎖。
func TestCodeUsedOnceUnderContention(t *testing.T) {
	testdb.LockCases(t, []string{"mcp_oauth_authorization_codes"}, func(t *testing.T, db *store.Store, _ bool) {
		s := newSite(t, db)
		newUsers(t, db, "u1")
		id := s.newClient(t, nil)["client_id"]
		code := s.newCode(t, "u1", id)
		responses := testdb.Contend(t, db, s, func(int) *http.Request {
			return newRequest("POST", "/api/oauth/token", "", codeGrantForm(id, code))
		})
		got, saved := testdb.Statuses(responses), testdb.One[int](t, db, "SELECT count(*) FROM mcp_oauth_tokens")
		if got[200] != 1 || got[400] != testdb.Workers-1 || saved != 2 {
			t.Errorf("回應 %v，存了 %d 個權杖", got, saved)
		}
	})
}

// 上一個測試的對照組：不看更新筆數，先查再寫，同一個授權碼會成功很多次。
func TestCodeCheckedBeforeWriteIsUnsafe(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	s := newSite(t, db)
	newUsers(t, db, "u1")
	hash := digest(s.newCode(t, "u1", s.newClient(t, nil)["client_id"]))
	testdb.SlowWrites(t, db, "mcp_oauth_authorization_codes")
	testdb.Warm(t, db, testdb.Workers)
	passed := make([]bool, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) {
		var consumed int64
		if err := db.Pool.QueryRow(t.Context(), "SELECT consumed_at FROM mcp_oauth_authorization_codes WHERE code_hash = $1", hash).Scan(&consumed); err != nil {
			t.Error(err)
		}
		if consumed == 0 {
			_, err := db.Pool.Exec(t.Context(), "UPDATE mcp_oauth_authorization_codes SET consumed_at = 1 WHERE code_hash = $1", hash)
			passed[i] = err == nil
		}
	})
	n := 0
	for _, ok := range passed {
		if ok {
			n++
		}
	}
	if n < 2 {
		t.Errorf("對照組只成功 %d 次，沒有重現問題", n)
	}
}

// 同一個更新權杖同時送出 20 次，只成功 1 次。其餘都算重複使用，所以整組權杖最後全部失效。
func TestRefreshUsedOnceUnderContention(t *testing.T) {
	testdb.LockCases(t, []string{"mcp_oauth_tokens"}, func(t *testing.T, db *store.Store, _ bool) {
		s := newSite(t, db)
		newUsers(t, db, "u1")
		id := s.newClient(t, nil)["client_id"]
		tokens := s.newTokens(t, "u1", id)
		responses := testdb.Contend(t, db, s, func(int) *http.Request {
			return newRequest("POST", "/api/oauth/token", "", refreshForm(id, tokens["refresh_token"]))
		})
		if got := testdb.Statuses(responses); got[200] != 1 || got[400] != testdb.Workers-1 {
			t.Errorf("回應 %v", got)
		}
		if live := liveTokens(t, db); live != 0 {
			t.Errorf("還有 %d 個權杖有效", live)
		}
	})
}

// 舊的更新權杖被重複使用時，另一邊正好拿新的更新權杖換發。整組都要失效，
// 不能讓剛換發出來的那一對逃過撤銷。
func TestRevocationCatchesConcurrentRotation(t *testing.T) {
	testdb.LockCases(t, nil, func(t *testing.T, db *store.Store, locked bool) {
		s := newSite(t, db)
		newUsers(t, db, "u1")
		id := s.newClient(t, nil)["client_id"]
		old := s.newTokens(t, "u1", id)
		_, current, _ := s.send(t, newRequest("POST", "/api/oauth/token", "", refreshForm(id, old["refresh_token"])))
		// 換發在寫完、提交之前停住，等其他請求都送達才放行。
		testdb.Exec(t, db, `CREATE FUNCTION public.test_hold_rotation() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN PERFORM pg_advisory_xact_lock_shared(20261224); RETURN NULL; END'`)
		testdb.Exec(t, db, `CREATE TRIGGER test_hold_rotation AFTER UPDATE ON mcp_oauth_tokens FOR EACH ROW
			WHEN (NEW.replaced_by_hash <> OLD.replaced_by_hash) EXECUTE FUNCTION public.test_hold_rotation()`)
		responses := make([]*httptest.ResponseRecorder, testdb.Workers)
		testdb.HeldBy(t, db, "SELECT pg_catalog.pg_advisory_xact_lock(20261224)", func(i int) {
			token := current["refresh_token"]
			if i > 0 {
				token = old["refresh_token"]
				for testdb.Waiting(t, db) == 0 && t.Context().Err() == nil {
					time.Sleep(10 * time.Millisecond)
				}
			}
			responses[i] = httptest.NewRecorder()
			s.ServeHTTP(responses[i], newRequest("POST", "/api/oauth/token", "", refreshForm(id, token)))
		})
		if got := testdb.Statuses(responses); got[200] != 1 || responses[0].Code != 200 {
			t.Fatalf("換發應該成功，得到 %v", got)
		}
		live := liveTokens(t, db)
		if locked && live != 0 {
			t.Errorf("撤銷後還有 %d 個權杖有效", live)
		}
		if !locked && live == 0 {
			t.Error("對照組沒有重現逃過撤銷的權杖，這個測試抓不到問題")
		}
	})
}

// 使用者按下中斷時，那個工具正好在換發。換好的那一組也要失效。
func TestDisconnectCatchesConcurrentRotation(t *testing.T) {
	testdb.LockCases(t, nil, func(t *testing.T, db *store.Store, locked bool) {
		s := newSite(t, db)
		newUsers(t, db, "u1")
		id := s.newClient(t, nil)["client_id"]
		tokens := s.newTokens(t, "u1", id)
		testdb.Exec(t, db, `CREATE FUNCTION public.test_hold_rotation() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN PERFORM pg_advisory_xact_lock_shared(20261225); RETURN NULL; END'`)
		testdb.Exec(t, db, `CREATE TRIGGER test_hold_rotation AFTER UPDATE ON mcp_oauth_tokens FOR EACH ROW
			WHEN (NEW.replaced_by_hash <> OLD.replaced_by_hash) EXECUTE FUNCTION public.test_hold_rotation()`)
		responses := make([]*httptest.ResponseRecorder, testdb.Workers)
		testdb.HeldBy(t, db, "SELECT pg_catalog.pg_advisory_xact_lock(20261225)", func(i int) {
			request := newRequest("POST", "/api/oauth/token", "", refreshForm(id, tokens["refresh_token"]))
			if i > 0 {
				request = newRequest("DELETE", "/api/user/mcp-oauth-connections/"+id.(string), "u1", nil)
				for testdb.Waiting(t, db) == 0 && t.Context().Err() == nil {
					time.Sleep(10 * time.Millisecond)
				}
			}
			responses[i] = httptest.NewRecorder()
			s.ServeHTTP(responses[i], request)
		})
		if responses[0].Code != 200 {
			t.Fatalf("換發得到 %d", responses[0].Code)
		}
		live := liveTokens(t, db)
		if locked && live != 0 {
			t.Errorf("中斷後還有 %d 個權杖有效", live)
		}
		if !locked && live == 0 {
			t.Error("對照組沒有重現逃過中斷的權杖，這個測試抓不到問題")
		}
	})
}

func liveTokens(t *testing.T, db *store.Store) int {
	t.Helper()
	return testdb.One[int](t, db, "SELECT count(*) FROM mcp_oauth_tokens WHERE revoked_at = 0")
}

// 用戶端總數有上限。只剩 1 個名額時同時註冊 20 個，只能成功 1 個。
func TestClientCapUnderContention(t *testing.T) {
	testdb.LockCases(t, nil, func(t *testing.T, db *store.Store, locked bool) {
		s := newSite(t, db)
		testdb.Exec(t, db, `INSERT INTO mcp_oauth_clients (client_id, client_id_issued_at, redirect_uris, client_name, created_at)
			SELECT 'fill-' || i, 0, '[]', 'x', $1 FROM generate_series(1, $2) i`, s.d.NowMS(), maxClients-1)
		// 註冊會先刪除過期的用戶端再讀取總數。擋住整張表的寫入會停在刪除，所以只擋新增。
		testdb.Exec(t, db, `CREATE FUNCTION public.test_hold_insert() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN PERFORM pg_advisory_xact_lock_shared(20261224); RETURN NEW; END'`)
		testdb.Exec(t, db, `CREATE TRIGGER test_hold_insert BEFORE INSERT ON mcp_oauth_clients FOR EACH ROW EXECUTE FUNCTION public.test_hold_insert()`)
		responses := make([]*httptest.ResponseRecorder, testdb.Workers)
		testdb.HeldBy(t, db, "SELECT pg_catalog.pg_advisory_xact_lock(20261224)", func(i int) {
			responses[i] = httptest.NewRecorder()
			s.ServeHTTP(responses[i], newRequest("POST", "/api/oauth/register", "", object{"redirect_uris": []string{callback}}))
		})
		got := testdb.Statuses(responses)
		if locked && (got[201] != 1 || got[429] != testdb.Workers-1) {
			t.Errorf("回應 %v", got)
		}
		if !locked && got[201] < 2 {
			t.Errorf("對照組回應 %v，沒有重現問題", got)
		}
	})
}

// 同一份 private_key_jwt 簽章同時使用 20 次，只成功 1 次。靠主鍵擋下，不需要鎖。
func TestAssertionUsedOnce(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	s := newSite(t, db)
	testdb.SlowWrites(t, db, "mcp_oauth_client_assertions")
	testdb.Warm(t, db, testdb.Workers)
	used := make([]bool, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) {
		var err error
		if used[i], err = s.consumeAssertion(t.Context(), "client", assertionClaims{"jti-0123456789abcdef", s.d.NowMS() + 1000}); err != nil {
			t.Error(err)
		}
	})
	n := 0
	for _, ok := range used {
		if ok {
			n++
		}
	}
	if n != 1 {
		t.Errorf("成功 %d 次", n)
	}
}
