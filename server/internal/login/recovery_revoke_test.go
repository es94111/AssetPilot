package login

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	ticketPath   = "/api/app/auth-ticket"
	callback     = "https://client.example/callback"
	pkceVerifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk" // RFC 7636 附錄 B 的範例
	pkce         = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
)

// grantsOf 是某人所有對外憑證的狀態，用來確認有沒有被動到。
func grantsOf(t *testing.T, db *store.Store, user string) string {
	t.Helper()
	return testdb.One[string](t, db, `SELECT concat_ws(' ',
		(SELECT string_agg('api' || id || ':' || revoked_at, ',' ORDER BY id) FROM api_tokens WHERE user_id = $1),
		(SELECT string_agg('mcp' || id || ':' || revoked_at, ',' ORDER BY id) FROM mcp_credentials WHERE user_id = $1),
		(SELECT string_agg('oauth' || token_hash || ':' || revoked_at, ',' ORDER BY token_hash) FROM mcp_oauth_tokens WHERE user_id = $1),
		(SELECT string_agg('code' || code_hash || ':' || consumed_at, ',' ORDER BY code_hash) FROM mcp_oauth_authorization_codes WHERE user_id = $1),
		(SELECT string_agg('link' || client_id, ',' ORDER BY client_id) FROM mcp_oauth_connections WHERE user_id = $1))`, user)
}

// grant 給一個人各種狀態的憑證：有效、剛好到期、已過期、已撤銷。
func grant(t *testing.T, db *store.Store, user string, now int64) {
	t.Helper()
	testdb.Exec(t, db, `INSERT INTO api_tokens (id, user_id, name, token_hash, created_at, expires_at, revoked_at) SELECT $1 || n, $1, n, $1 || n, 1, e, r
		FROM (VALUES ('1', 0, 0), ('2', $2::bigint, 0), ('3', $2::bigint - 1, 0), ('4', 0, 7)) v(n, e, r)`, user, now)
	testdb.Exec(t, db, `INSERT INTO mcp_credentials (id, user_id, name, token_hash, created_at, expires_at, revoked_at) SELECT $1 || n, $1, n, $1 || n, 1, e, r
		FROM (VALUES ('1', 0, 0), ('2', $2::bigint - 1, 0), ('3', $2::bigint, 7)) v(n, e, r)`, user, now)
	// a 有兩組有效的權杖，b 有一組，c 已撤銷，d 已過期。
	testdb.Exec(t, db, `INSERT INTO mcp_oauth_tokens (token_hash, token_type, family_id, user_id, client_id, client_name, resource, scope, issued_at, expires_at, revoked_at)
		SELECT $1 || n, k, n, $1, c, c, 'r', 'mcp:read', 1, e, r FROM (VALUES
		('1', 'access', 'a', $2::bigint + 1, 0), ('2', 'refresh', 'a', $2::bigint + 9, 0), ('3', 'refresh', 'a', $2::bigint + 9, 0), ('4', 'refresh', 'b', $2::bigint + 9, 0),
		('5', 'refresh', 'c', $2::bigint + 9, 7), ('6', 'access', 'd', $2::bigint, 0)) v(n, k, c, e, r)`, user, now)
	testdb.Exec(t, db, `INSERT INTO mcp_oauth_authorization_codes (code_hash, user_id, client_id, client_name, redirect_uri, code_challenge, resource, scope, created_at, expires_at, consumed_at)
		SELECT $1 || n, $1, 'e', 'e', 'r', 'c', 'r', 'mcp:read', 1, $2::bigint + 9, u FROM (VALUES ('1', 0), ('2', 7)) v(n, u)`, user, now)
	testdb.Exec(t, db, `INSERT INTO mcp_oauth_connections (user_id, client_id, client_name, first_connected_at, last_used_at) SELECT $1, c, c, 1, 1 FROM unnest(ARRAY['a', 'b', 'c', 'd']) c`, user)
}

// 復原成功時，API Token 和 AI 工具連線一併撤銷，筆數只算原本有效的。別人的，包括同一本共用帳本的成員，都不受影響。
func TestRecoveryRevokesGrants(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	now := f.d.NowMS()
	for _, user := range []string{"u1", "u2"} {
		testdb.User(t, f.db, user)
		grant(t, f.db, user, now)
	}
	testdb.Exec(t, f.db, `INSERT INTO financial_ledgers (id, owner_user_id, data_owner_id, name, is_shared, created_at, updated_at) VALUES ('shared', 'u1', 'ledger-data:shared', '家用', 1, 1, 1)`)
	testdb.Exec(t, f.db, `INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('shared', 'u1', 'owner', 1), ('shared', 'u2', 'editor', 1)`)
	mine, others := grantsOf(t, f.db, "u1"), grantsOf(t, f.db, "u2")
	codes := f.codes(t, f.session(t, "u1"))

	// 失敗的復原什麼都不能撤銷。
	recovery := f.beginRecovery(t, "u1@example.test", codes[0])
	old := newDevice(t).enroll(t, f.db, "u1")
	key, _ := f.challenge(t, recoverPath, recovery)
	wantError(t, "簽錯挑戰碼", f.do(t, "POST", completePath, recovery, fields{"challengeKey": key, "registration": newDevice(t).registration("other", site)}), 400, msgRegisterBad)
	wantError(t, "已註冊的 Passkey", f.do(t, "POST", completePath, recovery, f.completeBody(t, recovery, old)), 400, msgDuplicate)
	body := f.completeBody(t, recovery, newDevice(t))
	testdb.Exec(t, f.db, "UPDATE account_recovery_codes SET used_at = 1 WHERE id = (SELECT code_id FROM account_recovery_sessions)")
	wantError(t, "復原碼用過了", f.do(t, "POST", completePath, recovery, body), 401, msgNoRecovery)
	if got := grantsOf(t, f.db, "u1"); got != mine {
		t.Fatalf("復原失敗卻動到憑證：\n%s\n%s", mine, got)
	}

	recovery = f.beginRecovery(t, "u1@example.test", codes[1])
	w := f.do(t, "POST", completePath, recovery, f.completeBody(t, recovery, newDevice(t)))
	if out := decode(t, w); out["revokedApiTokens"] != 2.0 || out["revokedAiConnections"] != 3.0 || out["removedPasskeys"] != 0.0 {
		t.Errorf("得到 %s", w.Body)
	}
	want := fmt.Sprintf("apiu11:%[1]d,apiu12:%[1]d,apiu13:0,apiu14:7 mcpu11:%[1]d,mcpu12:0,mcpu13:7 "+
		"oauthu11:%[1]d,oauthu12:%[1]d,oauthu13:%[1]d,oauthu14:%[1]d,oauthu15:7,oauthu16:0 codeu11:%[1]d,codeu12:7", now)
	if got := grantsOf(t, f.db, "u1"); got != want {
		t.Errorf("撤銷後是\n%s\n應為\n%s", got, want)
	}
	if got := grantsOf(t, f.db, "u2"); got != others {
		t.Errorf("動到別人的憑證：\n%s\n%s", others, got)
	}
	if got := actions(t, f.db); !strings.Contains(got, `recovery_complete:success:{"removed_passkey_count":0,"revoked_ai_connection_count":3,"revoked_api_token_count":2}`) {
		t.Errorf("稽核 %s", got)
	}
}

// 復原碼在完成的瞬間被別的請求用掉時，交易全部還原，憑證維持有效。
func TestLostRecoveryRevokesNothing(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	grant(t, f.db, "u1", f.d.NowMS())
	before, recovery := grantsOf(t, f.db, "u1"), f.beginRecovery(t, "u1@example.test", f.codes(t, f.session(t, "u1"))[0])
	testdb.Exec(t, f.db, `CREATE FUNCTION skip_use() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NULL; END'`)
	testdb.Exec(t, f.db, `CREATE TRIGGER skip_use BEFORE UPDATE ON account_recovery_codes FOR EACH ROW EXECUTE FUNCTION skip_use()`)
	wantError(t, "復原碼剛被用掉", f.do(t, "POST", completePath, recovery, f.completeBody(t, recovery, newDevice(t))), 409, msgCodeUsed)
	if got := grantsOf(t, f.db, "u1"); got != before || count(t, f.db, "passkey_credentials") != 0 || count(t, f.db, "login_sessions WHERE revoked_at = 0") != 1 {
		t.Errorf("得到 %s，應為 %s", got, before)
	}
}

func form(r *http.Request, values url.Values) *http.Request {
	body := values.Encode()
	out := httptest.NewRequestWithContext(r.Context(), r.Method, r.URL.Path, strings.NewReader(body))
	out.Header = r.Header
	out.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	return out
}

func consent(client string) url.Values {
	return url.Values{"client_id": {client}, "response_type": {"code"}, "redirect_uri": {callback}, "code_challenge": {pkce},
		"code_challenge_method": {"S256"}, "scope": {"mcp:read"}, "resource": {site + "/api/mcp"}, "decision": {"allow"}}
}

// newClient 註冊一個 AI 工具。
func (f *fixture) newClient(t *testing.T) string {
	t.Helper()
	w := f.do(t, "POST", "/api/oauth/register", "", fields{"redirect_uris": []string{callback}, "client_name": "測試工具"})
	w.Code = map[int]int{201: 200}[w.Code]
	return decode(t, w)["client_id"].(string)
}

func (f *fixture) allow(t *testing.T, cookie, client string) string {
	t.Helper()
	w := f.serve(form(newRequest(t.Context(), "POST", "/api/oauth/authorize", cookie, nil), consent(client)))
	_, rest, _ := strings.Cut(w.Body.String(), "code=")
	code, _, _ := strings.Cut(rest, "&")
	if w.Code != 200 || code == "" {
		t.Fatalf("沒有授權碼：%d %s", w.Code, w.Body)
	}
	return code
}

func redeem(client, code string) url.Values {
	return url.Values{"grant_type": {"authorization_code"}, "client_id": {client}, "code": {code}, "code_verifier": {pkceVerifier},
		"redirect_uri": {callback}, "resource": {site + "/api/mcp"}}
}

// issuer 是用復原前的登入取得新憑證的一種方法。
type issuer struct {
	path string
	// prepare 在復原開始前準備第 i 個請求。
	prepare func(t *testing.T, f *fixture, cookie, client string, i int) *http.Request
	// 成功與被擋下的狀態碼。
	ok, denied int
	// live 是復原後不該存在的資料，keep 是復原本身留下的筆數。
	live string
	keep int
}

func jsonIssuer(path string, ok int, live string, keep int, body fields) issuer {
	return issuer{path, func(t *testing.T, _ *fixture, cookie, _ string, _ int) *http.Request {
		return newRequest(t.Context(), "POST", path, cookie, body)
	}, ok, 401, live, keep}
}

var issuers = map[string]issuer{
	"API Token": jsonIssuer("/api/user/api-tokens", 201, "api_tokens WHERE revoked_at = 0", 0, fields{"name": "x", "scopes": []string{"accounts:read"}}),
	"MCP 憑證":    jsonIssuer("/api/user/mcp-credentials", 201, "mcp_credentials WHERE revoked_at = 0", 0, fields{"name": "x"}),
	"重新產生復原碼":   jsonIssuer(codesPath, 200, "account_recovery_codes WHERE used_at = 0 AND revoked_at = 0", 0, fields{}),
	"授權碼": {"/api/oauth/authorize", func(t *testing.T, _ *fixture, cookie, client string, _ int) *http.Request {
		return form(newRequest(t.Context(), "POST", "/api/oauth/authorize", cookie, nil), consent(client))
	}, 200, 401, "mcp_oauth_authorization_codes WHERE consumed_at = 0", 0},
	"兌換授權碼": {"/api/oauth/token", func(t *testing.T, f *fixture, cookie, client string, _ int) *http.Request {
		return form(newRequest(t.Context(), "POST", "/api/oauth/token", "", nil), redeem(client, f.allow(t, cookie, client)))
	}, 200, 400, "(SELECT user_id FROM mcp_oauth_tokens WHERE revoked_at = 0 UNION ALL SELECT user_id FROM mcp_oauth_connections) x", 0},
	"換發權杖": {"/api/oauth/token", func(t *testing.T, f *fixture, cookie, client string, _ int) *http.Request {
		tokens := decode(t, f.serve(form(newRequest(t.Context(), "POST", "/api/oauth/token", "", nil), redeem(client, f.allow(t, cookie, client)))))
		return form(newRequest(t.Context(), "POST", "/api/oauth/token", "", nil), url.Values{
			"grant_type": {"refresh_token"}, "client_id": {client}, "refresh_token": {tokens["refresh_token"].(string)}, "resource": {site + "/api/mcp"}})
	}, 200, 400, "mcp_oauth_tokens WHERE revoked_at = 0", 0},
	"App 登入票券": {ticketPath + "/exchange", func(t *testing.T, f *fixture, cookie, _ string, _ int) *http.Request {
		ticket := decode(t, f.do(t, "POST", ticketPath+"?deviceNonce=d", cookie, nil))["ticket"]
		return newRequest(t.Context(), "POST", ticketPath+"/exchange", "", fields{"ticket": ticket, "deviceNonce": "d"})
	}, 200, 401, "login_sessions WHERE revoked_at = 0", 1},
	"登記 Passkey": {registerPath, func(t *testing.T, f *fixture, cookie, _ string, _ int) *http.Request {
		key, value := f.challenge(t, accountChallengePath, cookie)
		return newRequest(t.Context(), "POST", registerPath, cookie, fields{"challengeKey": key, "registration": newDevice(t).registration(value, site)})
	}, 200, 401, "passkey_credentials", 1},
}

// lateAttempt 是一次復原加上 Workers-1 個用舊登入取得憑證的請求。
type lateAttempt struct {
	f        *fixture
	complete *http.Request
	requests []*http.Request
}

func newLateAttempt(t *testing.T, s *store.Store, by issuer) *lateAttempt {
	t.Helper()
	f := setup(t, s, map[string]string{"APP_URL": site})
	testdb.User(t, s, "u1")
	cookie, client := f.session(t, "u1"), f.newClient(t)
	recovery := f.beginRecovery(t, "u1@example.test", f.codes(t, cookie)[0])
	body := f.completeBody(t, recovery, newDevice(t))
	body["removeOtherPasskeys"] = true
	a := &lateAttempt{f: f, complete: newRequest(t.Context(), "POST", completePath, recovery, body)}
	for i := range testdb.Workers - 1 {
		a.requests = append(a.requests, by.prepare(t, f, cookie, client, i))
	}
	// 平常互相等待時 PostgreSQL 會中斷其中一個，InTx 再重做，測試看不出來。
	// 這裡改成等 20 秒就直接失敗，上鎖順序有錯時測試一定會失敗。
	for _, set := range []string{"deadlock_timeout = '10min'", "lock_timeout = '20s'"} {
		testdb.Exec(t, s, "ALTER DATABASE "+pgx.Identifier{testdb.One[string](t, s, "SELECT current_database()")}.Sanitize()+" SET "+set)
	}
	s.Pool.Reset() // 新的連線才會套用
	testdb.Warm(t, s, testdb.Workers)
	return a
}

// 復原和 19 個用舊登入取得憑證的請求同時送出，不論誰先拿到鎖，最後都不能留下任何一個還有效的憑證。
//
// 測試先佔住使用者資料列，讓指定的一方先排隊，順序才固定。
func TestRecoveryBeatsLateGrants(t *testing.T) {
	for name, by := range issuers {
		for _, recoveryFirst := range []bool{true, false} {
			if !recoveryFirst && by.path == codesPath {
				continue // 先重新產生復原碼時，進行中的復原會失效，不是這裡要測的
			}
			t.Run(fmt.Sprintf("%s/復原先=%v", name, recoveryFirst), func(t *testing.T) {
				s := testdb.NewSize(t, testdb.Workers+2)
				a := newLateAttempt(t, s, by)
				gate, err := s.Pool.Begin(t.Context())
				if err != nil {
					t.Fatal(err)
				}
				if _, err := gate.Exec(t.Context(), "SELECT FROM users FOR UPDATE"); err != nil {
					t.Fatal(err)
				}
				var recovered *httptest.ResponseRecorder
				late := make([]*httptest.ResponseRecorder, len(a.requests))
				finished := make(chan struct{}, 2)
				start := map[bool]func(){
					true: func() { recovered = a.f.serve(a.complete); finished <- struct{}{} },
					false: func() {
						testdb.Together(len(late), func(i int) { late[i] = a.f.serve(a.requests[i]) })
						finished <- struct{}{}
					},
				}
				go start[recoveryFirst]()
				wait(t, s, map[bool]int{true: 1, false: len(late)}[recoveryFirst])
				go start[!recoveryFirst]()
				wait(t, s, testdb.Workers)
				if err := gate.Commit(t.Context()); err != nil {
					t.Fatal(err)
				}
				<-finished
				<-finished
				got := testdb.Statuses(late)
				t.Logf("復原 %d，其餘 %v", recovered.Code, got)
				if recovered.Code != 200 || got[by.ok]+got[by.denied] != len(late) || recoveryFirst && got[by.ok] != 0 || !recoveryFirst && got[by.ok] == 0 {
					t.Errorf("復原 %d %s，其餘 %v，例如 %s", recovered.Code, recovered.Body, got, late[0].Body)
				}
				if live := count(t, s, by.live); live != by.keep {
					t.Errorf("復原後還有 %d 個有效，應為 %d", live, by.keep)
				}
			})
		}
	}
}

// 上一個測試的對照組：通過登入檢查之後不再確認就寫入，復原後會留下有效的權杖。
func TestGrantWithoutRecheckSurvivesRecovery(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers+2)
	a := newLateAttempt(t, s, issuers["API Token"])
	checked, done := make(chan struct{}, len(a.requests)), make(chan struct{})
	testdb.Together(testdb.Workers, func(i int) {
		if i == len(a.requests) {
			for range a.requests {
				<-checked
			}
			if w := a.f.serve(a.complete); w.Code != 200 {
				t.Errorf("復原得到 %d %s", w.Code, w.Body)
			}
			close(done)
			return
		}
		id, err := a.f.d.Auth.Authenticate(a.requests[i])
		checked <- struct{}{}
		<-done
		if err == nil {
			_, err = s.Pool.Exec(t.Context(), `INSERT INTO api_tokens (id, user_id, name, token_hash, created_at) VALUES ($1, $2, 'x', $1, 1)`, fmt.Sprint(i), id.OwnerID)
		}
		if err != nil {
			t.Error(err)
		}
	})
	if live := count(t, s, "api_tokens WHERE revoked_at = 0"); live != len(a.requests) {
		t.Errorf("對照組只留下 %d 個，沒有重現問題", live)
	}
}

// DeleteUser 是正式的刪除帳號，由 delete_user_test.go 設定。
var DeleteUser func(ctx context.Context, d *core.Deps, userID string) error

// 復原、刪除帳號，以及取得憑證的請求同時進行，三邊的上鎖順序不能互相等待，帳號刪除後也不能留下任何憑證。
func TestRecoveryAndDeletionDoNotDeadlock(t *testing.T) {
	for _, name := range []string{"API Token", "MCP 憑證", "授權碼", "兌換授權碼", "換發權杖", "App 登入票券"} {
		t.Run(name, func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers+2)
			a := newLateAttempt(t, s, issuers[name])
			late := make([]*httptest.ResponseRecorder, testdb.Workers-2)
			var recovered *httptest.ResponseRecorder
			testdb.Held(t, s, "login_sessions", func(i int) {
				switch i {
				case 0:
					recovered = a.f.serve(a.complete)
				case 1:
					if err := DeleteUser(t.Context(), a.f.d, "u1"); err != nil {
						t.Errorf("刪除帳號：%v", err)
					}
				default:
					late[i-2] = a.f.serve(a.requests[i-2])
				}
			})
			got := testdb.Statuses(late)
			t.Logf("復原 %d，其餘 %v", recovered.Code, got)
			if recovered.Code >= 500 || got[500] != 0 {
				t.Errorf("復原 %d %s，其餘 %v", recovered.Code, recovered.Body, got)
			}
			if left := strings.TrimSpace(grantsOf(t, s, "u1")); left != "" || count(t, s, "login_sessions") != 0 {
				t.Errorf("刪除後還有 %s", left)
			}
		})
	}
}

// wait 等到有 n 條連線卡在鎖上。
func wait(t *testing.T, s *store.Store, n int) {
	t.Helper()
	for range 200 {
		if testdb.Waiting(t, s) >= n {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Errorf("只有 %d 條在等，應為 %d", testdb.Waiting(t, s), n)
}
